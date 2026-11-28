package api

import (
	"log"
	"net/http"
	"time"
)

// Only operational metadata is collected. Upload bodies and account IDs stay out of the event table.
type operationResponse struct {
	http.ResponseWriter
	code, requestID string
	status          int
}

func (o *operationResponse) WriteHeader(status int) {
	if o.status == 0 {
		o.status = status
	}
	o.ResponseWriter.WriteHeader(status)
}

func (o *operationResponse) Write(data []byte) (int, error) {
	if o.status == 0 {
		o.status = http.StatusOK
	}
	return o.ResponseWriter.Write(data)
}

func operationID() string {
	id, err := randomToken()
	if err != nil {
		return "unavailable"
	}
	return id
}

const insertOperation = "INSERT INTO ops_events(at_ms,kind,source,outcome,code,request_id) VALUES(?,?,?,?,?,?)"

func (s *Server) recordOperation(kind, source, outcome, code, requestID string) {
	if requestID == "" {
		requestID = operationID()
	}
	if _, err := s.db.Exec(insertOperation, time.Now().UnixMilli(), kind, source, outcome, code, requestID); err != nil {
		log.Printf("%s observation could not be stored (request_id=%s)", kind, requestID)
	}
}
