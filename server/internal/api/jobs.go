package api

import (
	"context"
	"io"
	"net/http"
	"time"
)

type reportJobKey struct{}

type jobWriter struct {
	header http.Header
	status int
}

func (w *jobWriter) Header() http.Header { return w.header }
func (w *jobWriter) WriteHeader(status int) {
	if w.status == 0 {
		w.status = status
	}
}
func (w *jobWriter) Write(data []byte) (int, error) {
	if w.status == 0 {
		w.status = http.StatusOK
	}
	return io.Discard.Write(data)
}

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
				s.failReportJob(child, source, jobID)
			}
			return
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, "/", nil)
		if err != nil {
			s.failReportJob(child, source, jobID)
			return
		}
		req.SetPathValue("childID", child)
		var body reportRequest
		body.Source = source
		body.Period.From = end.AddDate(0, 0, -6).Format("2006-01-02")
		body.Period.To = endDate
		w := &jobWriter{header: make(http.Header)}
		s.generateReport(w, req, user{ID: parent, Role: "parent"}, body, end)
		if ctx.Err() != nil {
			return
		}
		if w.status >= 400 {
			s.failReportJob(child, source, jobID)
			return
		}
		_, _ = s.db.Exec("DELETE FROM report_jobs WHERE child_id=? AND source=? AND job_id=?", child, source, jobID)
	}()
}

func (s *Server) failReportJob(child, source, jobID string) {
	_, _ = s.db.Exec("UPDATE report_jobs SET status='error' WHERE child_id=? AND source=? AND job_id=?", child, source, jobID)
}
