package httpapi

import (
	"crypto/subtle"
	"net/http"
	"strings"

	"github.com/maket12/nomad-stay/backend/internal/service"
)

type bearerAuth struct {
	auth       *service.Auth
	demoToken1 string
	demoToken2 string
}

func (a bearerAuth) withUser(next func(http.ResponseWriter, *http.Request, string)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		userID := a.userID(r.Header.Get("Authorization"))
		if userID == "" {
			w.Header().Set("WWW-Authenticate", "Bearer")
			writeError(w, http.StatusUnauthorized, "a valid bearer token is required")
			return
		}
		next(w, r, userID)
	}
}

func (a bearerAuth) userID(authorization string) string {
	parts := strings.Fields(authorization)
	if len(parts) != 2 || !strings.EqualFold(parts[0], "Bearer") {
		return ""
	}
	token := parts[1]
	if a.demoToken1 != "" && subtle.ConstantTimeCompare([]byte(token), []byte(a.demoToken1)) == 1 {
		return "demo-1"
	}
	if a.demoToken2 != "" && subtle.ConstantTimeCompare([]byte(token), []byte(a.demoToken2)) == 1 {
		return "demo-2"
	}
	if a.auth == nil {
		return ""
	}
	userID, err := a.auth.VerifyAccessToken(token)
	if err != nil || !uuidPattern.MatchString(userID) {
		return ""
	}
	return userID
}

type authHandler struct {
	auth *service.Auth
}

type authRequest struct {
	Email    string `json:"email"`
	Password string `json:"password"`
}

type registeredUserResponse struct {
	ID    string `json:"id"`
	Email string `json:"email"`
}

type loginResponse struct {
	AccessToken string `json:"access_token"`
	TokenType   string `json:"token_type"`
	ExpiresIn   int    `json:"expires_in"`
}

func (h authHandler) register(w http.ResponseWriter, r *http.Request) {
	var input authRequest
	if !readJSON(w, r, &input) {
		writeError(w, http.StatusBadRequest, "invalid registration request")
		return
	}
	user, err := h.auth.Register(r.Context(), input.Email, input.Password)
	if err != nil {
		writeServiceError(w, err, "could not register user")
		return
	}
	writeJSON(w, http.StatusCreated, registeredUserResponse{ID: user.ID, Email: user.Email})
}

func (h authHandler) login(w http.ResponseWriter, r *http.Request) {
	var input authRequest
	if !readJSON(w, r, &input) {
		writeError(w, http.StatusBadRequest, "invalid login request")
		return
	}
	token, expiresIn, err := h.auth.Login(r.Context(), input.Email, input.Password)
	if err != nil {
		writeServiceError(w, err, "could not log in")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, loginResponse{AccessToken: token, TokenType: "Bearer", ExpiresIn: expiresIn})
}

func (h authHandler) profile(w http.ResponseWriter, r *http.Request, userID string) {
	user, err := h.auth.Profile(r.Context(), userID)
	if err != nil {
		writeServiceError(w, err, "could not load profile")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, registeredUserResponse{ID: user.ID, Email: user.Email})
}
