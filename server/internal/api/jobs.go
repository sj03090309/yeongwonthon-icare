package api

import (
	"context"
	"database/sql"
	"io"
	"log"
	"net/http"
	"time"
)

type reportJobKey struct{}

type jobWriter http.Header

func (w jobWriter) Header() http.Header            { return http.Header(w) }
func (w jobWriter) WriteHeader(int)                {}
func (w jobWriter) Write(data []byte) (int, error) { return io.Discard.Write(data) }

func (s *Server) resumeReports() error {
	rows, err := s.db.Query("SELECT child_id,source,job_id,period_end FROM report_jobs WHERE status='pending'")
	if err != nil {
		return err
	}
	type pending struct{ child, source, id, end string }
	jobs := []pending{}
	for rows.Next() {
		var job pending
		if err = rows.Scan(&job.child, &job.source, &job.id, &job.end); err != nil {
			rows.Close()
			return err
		}
		jobs = append(jobs, job)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return err
	}
	for _, job := range jobs {
		s.scheduleReport(job.child, job.source, job.id, job.end)
	}
	return nil
}

func (s *Server) scheduleReport(child, source, jobID, endDate string) {
	s.jobsMu.Lock()
	if s.closing {
		s.jobsMu.Unlock()
		return
	}
	s.jobs.Add(1)
	s.jobsMu.Unlock()
	go func() {
		defer s.jobs.Done()
		ctx := context.WithValue(s.jobContext, reportJobKey{}, jobID)
		var parent string
		err := s.db.QueryRowContext(ctx, `SELECT p.user_id FROM family_members c JOIN family_members p ON p.family_id=c.family_id LEFT JOIN member_state m ON m.user_id=p.user_id WHERE c.user_id=? AND c.role='child' AND p.role='parent' AND COALESCE(m.status,'active')='active' LIMIT 1`, child).Scan(&parent)
		end, parseErr := time.Parse("2006-01-02", endDate)
		if err != nil || parseErr != nil {
			if ctx.Err() == nil {
				code := "REPORT_JOB_FAILED"
				if err == sql.ErrNoRows && parseErr == nil {
					code = ""
				}
				s.failReportJob(child, source, jobID, code, "")
			}
			return
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, "/", nil)
		if err != nil {
			s.failReportJob(child, source, jobID, "REPORT_JOB_FAILED", "")
			return
		}
		req.SetPathValue("childID", child)
		var body reportRequest
		body.Source = source
		body.Period.From = end.AddDate(0, 0, -6).Format("2006-01-02")
		body.Period.To = endDate
		w := &operationResponse{ResponseWriter: make(jobWriter)}
		s.generateReport(w, req, user{ID: parent, Role: "parent"}, body, end)
		if ctx.Err() != nil {
			return
		}
		if w.status >= http.StatusBadRequest {
			code := ""
			if w.status >= http.StatusInternalServerError {
				code = w.code
			}
			s.failReportJob(child, source, jobID, code, w.requestID)
			return
		}
		_, _ = s.db.Exec("DELETE FROM report_jobs WHERE child_id=? AND source=? AND job_id=?", child, source, jobID)
	}()
}

func (s *Server) failReportJob(child, source, jobID, code, requestID string) {
	if requestID == "" {
		requestID = operationID()
	}
	if err := s.storeReportJobFailure(child, source, jobID, code, requestID); err != nil {
		log.Printf("report job state could not be stored (request_id=%s)", requestID)
	}
}

func (s *Server) storeReportJobFailure(child, source, jobID, code, requestID string) error {
	tx, err := s.db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	// Keep the failed marker used by Android to retry. Expected access or
	// consent changes stop the job without recording a technical error.
	result, err := tx.Exec("UPDATE report_jobs SET status='error' WHERE child_id=? AND source=? AND job_id=? AND status='pending'", child, source, jobID)
	if err != nil {
		return err
	}
	changed, err := result.RowsAffected()
	if err != nil {
		return err
	}
	if changed > 0 && code != "" {
		if _, err := tx.Exec(insertOperation, time.Now().UnixMilli(), "report", source, "error", code, requestID); err != nil {
			return err
		}
	}
	return tx.Commit()
}
