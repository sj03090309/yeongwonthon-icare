package api

import (
	"database/sql"
	"encoding/hex"
	"net/http"
	"strings"
	"time"
)

func (s *Server) childDeviceSession(w http.ResponseWriter, r *http.Request) {
	var body struct {
		DeviceCredential string `json:"device_credential"`
		familyJoinInput
	}
	if !decode(w, r, &body) {
		return
	}
	deviceKey, err := hex.DecodeString(body.DeviceCredential)
	enrolling := body.Code != "" || body.Version != "" || body.DisplayName != "" || body.Scopes != nil
	if err != nil || len(deviceKey) != 32 || body.DeviceCredential != strings.ToLower(body.DeviceCredential) ||
		(enrolling && !body.familyJoinInput.valid()) {
		writeError(w, 422, "INVALID_REQUEST")
		return
	}

	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	defer tx.Rollback()

	now := time.Now().UTC()
	deviceHash := hashed(body.DeviceCredential)
	inviteHash := hashed(body.Code)
	var child, previousInvite, status string
	// Preserve a previously linked child device when its legacy session expires.
	err = tx.QueryRowContext(ctx, `SELECT d.child_id, d.invite_hash, COALESCE(m.status,'active')
		FROM child_device_accounts d JOIN users u ON u.id=d.child_id AND u.role='child'
		LEFT JOIN member_state m ON m.user_id=d.child_id WHERE d.credential_hash=?
		UNION ALL
		SELECT d.user_id, '', COALESCE(m.status,'active')
		FROM demo_device_accounts d JOIN users u ON u.id=d.user_id AND u.role='child'
		JOIN family_members f ON f.user_id=d.user_id AND f.role='child'
		LEFT JOIN member_state m ON m.user_id=d.user_id WHERE d.credential_hash=?
		LIMIT 1`, deviceHash, deviceHash).
		Scan(&child, &previousInvite, &status)
	switch err {
	case nil:
		if status != "active" {
			writeError(w, 403, "ACCOUNT_UNAVAILABLE")
			return
		}
		// The same device can recover from a lost enrollment response.
		if enrolling && previousInvite != inviteHash {
			writeError(w, 409, "CONFLICT")
			return
		}
	case sql.ErrNoRows:
		if !enrolling {
			writeError(w, 404, "NOT_FOUND")
			return
		}
		family, ok := claimFamilyInvite(w, r, tx, inviteHash, now)
		if !ok {
			return
		}
		child, err = randomToken()
		if err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if _, err = tx.ExecContext(ctx, "INSERT INTO users VALUES(?,?,?)", child, "child", now.Format(time.RFC3339Nano)); err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if _, err = tx.ExecContext(ctx, "INSERT INTO child_device_accounts VALUES(?,?,?)", deviceHash, child, inviteHash); err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
		if err = recordFamilyJoin(ctx, tx, family, child, inviteHash, body.familyJoinInput, now); err != nil {
			writeError(w, 500, "INTERNAL_ERROR")
			return
		}
	default:
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}

	session, err := issueSession(ctx, tx, user{ID: child, Role: "child"}, now.Add(8*time.Hour))
	if err != nil || tx.Commit() != nil {
		writeError(w, 500, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, 200, session)
}
