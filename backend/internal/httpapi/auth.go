package httpapi

import (
	"net/http"

	"github.com/maket12/nomad-stay/backend/internal/service"
)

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
