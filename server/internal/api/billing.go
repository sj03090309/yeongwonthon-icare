package api

import (
	"context"
	"database/sql"
	"errors"
	"net/http"
	"slices"
	"time"
)

const (
	basicPlanID = "basic"
	bluePlanID  = "blue"
	goldPlanID  = "gold"
	billingMode = "simulated"

	benefitBadge                   = "subscription_badge"
	benefitDetailedInterests       = "detailed_interests"
	benefitWeeklyReport            = "weekly_report"
	benefitEnhancedRecommendations = "enhanced_recommendations"
	benefitMonthlyReport           = "monthly_report"
	benefitMultiChildAnalysis      = "multi_child_analysis"
)

type billingPlan struct {
	PlanID          string   `json:"planId"`
	DisplayName     string   `json:"displayName"`
	MonthlyPriceKrw int      `json:"monthlyPriceKrw"`
	Badge           *string  `json:"badge"`
	Benefits        []string `json:"benefits"`
}

var billingPlans = []billingPlan{
	{PlanID: basicPlanID, DisplayName: "BASIC", Benefits: []string{}},
	{
		PlanID: bluePlanID, DisplayName: "BLUE", MonthlyPriceKrw: 9900,
		Badge: strPtr(bluePlanID),
		Benefits: []string{
			benefitBadge, benefitDetailedInterests, benefitWeeklyReport, benefitEnhancedRecommendations,
		},
	},
	{
		PlanID: goldPlanID, DisplayName: "GOLD", MonthlyPriceKrw: 19900,
		Badge: strPtr(goldPlanID),
		Benefits: []string{
			benefitBadge, benefitDetailedInterests, benefitWeeklyReport, benefitEnhancedRecommendations,
			benefitMonthlyReport, benefitMultiChildAnalysis,
		},
	},
}

var availableBillingBenefits = []string{benefitBadge, benefitDetailedInterests, benefitWeeklyReport, benefitEnhancedRecommendations, benefitMonthlyReport, benefitMultiChildAnalysis}

func strPtr(value string) *string { return &value }

func findBillingPlan(id string) (billingPlan, bool) {
	for _, plan := range billingPlans {
		if plan.PlanID == id {
			return plan, true
		}
	}
	return billingPlan{}, false
}

type subscriptionEntitlements struct {
	SubscriptionBadge       bool `json:"subscriptionBadge"`
	DetailedInterests       bool `json:"detailedInterests"`
	WeeklyReport            bool `json:"weeklyReport"`
	EnhancedRecommendations bool `json:"enhancedRecommendations"`
	MonthlyReport           bool `json:"monthlyReport"`
	MultiChildAnalysis      bool `json:"multiChildAnalysis"`
}

type subscription struct {
	PlanID            string                   `json:"planId"`
	Status            string                   `json:"status"`
	BillingMode       string                   `json:"billingMode"`
	MonthlyPriceKrw   int                      `json:"monthlyPriceKrw"`
	Badge             *string                  `json:"badge"`
	Entitlements      subscriptionEntitlements `json:"entitlements"`
	AvailableBenefits []string                 `json:"availableBenefits"`
	UpdatedAt         *string                  `json:"updatedAt"`
}

func subscriptionFor(plan billingPlan, updatedAt *string) subscription {
	return subscription{
		PlanID:            plan.PlanID,
		Status:            "active",
		BillingMode:       billingMode,
		MonthlyPriceKrw:   plan.MonthlyPriceKrw,
		Badge:             plan.Badge,
		AvailableBenefits: availableBillingBenefits,
		UpdatedAt:         updatedAt,
		Entitlements: subscriptionEntitlements{
			SubscriptionBadge:       slices.Contains(plan.Benefits, benefitBadge),
			DetailedInterests:       slices.Contains(plan.Benefits, benefitDetailedInterests),
			WeeklyReport:            slices.Contains(plan.Benefits, benefitWeeklyReport),
			EnhancedRecommendations: slices.Contains(plan.Benefits, benefitEnhancedRecommendations),
			MonthlyReport:           slices.Contains(plan.Benefits, benefitMonthlyReport),
			MultiChildAnalysis:      slices.Contains(plan.Benefits, benefitMultiChildAnalysis),
		},
	}
}

type subscriptionQuerier interface {
	QueryRowContext(context.Context, string, ...any) *sql.Row
}

func readSubscription(ctx context.Context, db subscriptionQuerier, userID string) (subscription, error) {
	var id, timestamp string
	var updatedAt *string
	err := db.QueryRowContext(ctx, "SELECT plan_id, updated_at FROM subscriptions WHERE user_id=?", userID).Scan(&id, &timestamp)
	switch {
	case errors.Is(err, sql.ErrNoRows):
		id = basicPlanID
	case err != nil:
		return subscription{}, err
	default:
		updatedAt = &timestamp
	}

	plan, ok := findBillingPlan(id)
	if !ok {
		return subscription{}, errors.New("unknown subscription plan")
	}
	return subscriptionFor(plan, updatedAt), nil
}

func (s *Server) getBillingPlans(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.role(w, r, "parent"); !ok {
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"billingMode":       billingMode,
		"currency":          "KRW",
		"plans":             billingPlans,
		"availableBenefits": availableBillingBenefits,
	})
}

func (s *Server) getSubscription(w http.ResponseWriter, r *http.Request) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	current, err := readSubscription(r.Context(), s.db, u.ID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
		return
	}
	writeJSON(w, http.StatusOK, current)
}

func (s *Server) demoCheckout(w http.ResponseWriter, r *http.Request) {
	s.handleSubscriptionChange(w, r, false)
}

func (s *Server) cancelSubscription(w http.ResponseWriter, r *http.Request) {
	s.handleSubscriptionChange(w, r, true)
}

func (s *Server) handleSubscriptionChange(w http.ResponseWriter, r *http.Request, cancel bool) {
	u, ok := s.role(w, r, "parent")
	if !ok {
		return
	}
	// The server entry point supplies a code only when the closed demo environment is enabled.
	if s.config.DemoCode == "" {
		writeError(w, http.StatusForbidden, "FORBIDDEN")
		return
	}
	keys := r.Header.Values("Idempotency-Key")
	if len(keys) != 1 || !validConsentRequestKey(keys[0]) {
		writeError(w, http.StatusBadRequest, "INVALID_REQUEST")
		return
	}

	id := basicPlanID
	if cancel {
		var body *struct{}
		if err := decodeJSON(w, r, &body); err != nil || body == nil {
			writeError(w, http.StatusBadRequest, "INVALID_REQUEST")
			return
		}
	} else {
		var body *struct {
			PlanID string `json:"planId"`
		}
		if err := decodeJSON(w, r, &body); err != nil || body == nil || body.PlanID == basicPlanID {
			writeError(w, http.StatusBadRequest, "INVALID_REQUEST")
			return
		}
		id = body.PlanID
	}
	plan, ok := findBillingPlan(id)
	if !ok {
		writeError(w, http.StatusBadRequest, "INVALID_REQUEST")
		return
	}

	current, err := s.changeSubscription(r.Context(), u.ID, keys[0], plan)
	switch {
	case errors.Is(err, errBillingConflict):
		writeError(w, http.StatusConflict, "CONFLICT")
	case err != nil:
		writeError(w, http.StatusInternalServerError, "INTERNAL_ERROR")
	default:
		writeJSON(w, http.StatusOK, current)
	}
}

var errBillingConflict = errors.New("billing key already used for a different plan")

func (s *Server) changeSubscription(ctx context.Context, userID, key string, plan billingPlan) (subscription, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return subscription{}, err
	}
	defer tx.Rollback()

	// Claim the key before reading the plan so concurrent writers cannot observe stale state.
	claimed, err := tx.ExecContext(ctx, `INSERT INTO billing_requests(user_id,request_key,plan_id)
		VALUES(?,?,?) ON CONFLICT(user_id,request_key) DO NOTHING`, userID, key, plan.PlanID)
	if err != nil {
		return subscription{}, err
	}
	count, err := claimed.RowsAffected()
	if err != nil {
		return subscription{}, err
	}
	if count == 0 {
		var previousTarget string
		if err = tx.QueryRowContext(ctx, "SELECT plan_id FROM billing_requests WHERE user_id=? AND request_key=?", userID, key).Scan(&previousTarget); err != nil {
			return subscription{}, err
		}
		if previousTarget != plan.PlanID {
			return subscription{}, errBillingConflict
		}
		return readSubscription(ctx, tx, userID)
	}

	current, err := readSubscription(ctx, tx, userID)
	if err != nil {
		return subscription{}, err
	}
	if current.PlanID != plan.PlanID {
		now := time.Now().UTC().Format(time.RFC3339Nano)
		eventID, err := randomToken()
		if err != nil {
			return subscription{}, err
		}
		if _, err = tx.ExecContext(ctx, `INSERT INTO subscriptions(user_id,plan_id,updated_at) VALUES(?,?,?)
			ON CONFLICT(user_id) DO UPDATE SET plan_id=excluded.plan_id, updated_at=excluded.updated_at`,
			userID, plan.PlanID, now); err != nil {
			return subscription{}, err
		}
		if _, err = tx.ExecContext(ctx, `INSERT INTO billing_events(id,user_id,request_key,previous_plan_id,plan_id,amount_krw,created_at)
			VALUES(?,?,?,?,?,?,?)`, eventID, userID, key, current.PlanID, plan.PlanID, plan.MonthlyPriceKrw, now); err != nil {
			return subscription{}, err
		}
		current = subscriptionFor(plan, &now)
	}
	if err = tx.Commit(); err != nil {
		return subscription{}, err
	}
	return current, nil
}
