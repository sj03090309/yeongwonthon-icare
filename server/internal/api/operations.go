package api

import (
	"log"
	"net/http"
	"time"
)

// Only operational metadata is collected. Upload bodies and account IDs stay out of this table.
type uploadObservation struct {
	http.ResponseWriter
	source, code, requestID string
	status                  int
}

func (o *uploadObservation) WriteHeader(status int) {
	o.status = status
	o.ResponseWriter.WriteHeader(status)
}
func (s *Server) finishUpload(o *uploadObservation) {
	outcome := "ok"
	if o.status >= 400 {
		outcome = "error"
	}
	if o.requestID == "" {
		o.requestID, _ = randomToken()
	}
	if _, err := s.db.Exec("INSERT INTO ops_events(at_ms,kind,source,outcome,code,request_id) VALUES(?,'upload',?,?,?,?)", time.Now().UnixMilli(), o.source, outcome, o.code, o.requestID); err != nil {
		log.Print("upload observation could not be stored")
	}
}
