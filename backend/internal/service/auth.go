package service

import (
	"context"
	"errors"
	"fmt"
	"net/mail"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/golang-jwt/jwt/v5"
	"github.com/maket12/nomad-stay/backend/internal/domain"
	"golang.org/x/crypto/bcrypt"
)

const (
	passwordCost        = 12
	maxPasswordBytes    = 72
	accessTokenLifetime = time.Hour
	accessTokenIssuer   = "nomadstay"
)

type UserRepository interface {
	CreateUser(ctx context.Context, email, passwordHash string) (domain.User, error)
	UserByEmail(ctx context.Context, email string) (domain.User, error)
	UserByID(ctx context.Context, userID string) (domain.User, error)
}

type Auth struct {
	users      UserRepository
	signingKey []byte
	dummyHash  []byte
}

func NewAuth(users UserRepository, signingSecret string) (*Auth, error) {
	if len(signingSecret) < 32 {
		return nil, errors.New("AUTH_JWT_SECRET must contain at least 32 bytes")
	}
	dummyHash, err := bcrypt.GenerateFromPassword([]byte("unused password"), passwordCost)
	if err != nil {
		return nil, fmt.Errorf("prepare password verifier: %w", err)
	}
	return &Auth{users: users, signingKey: []byte(signingSecret), dummyHash: dummyHash}, nil
}

func (a *Auth) Register(ctx context.Context, email, password string) (domain.User, error) {
	email, ok := normalizeEmail(email)
	if !ok {
		return domain.User{}, domain.ValidationError("invalid email address")
	}
	if utf8.RuneCountInString(password) < 12 || len(password) > maxPasswordBytes {
		return domain.User{}, domain.ValidationError("password must be at least 12 characters and at most 72 bytes")
	}
	if strings.ContainsRune(password, 0) {
		return domain.User{}, domain.ValidationError("invalid password")
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(password), passwordCost)
	if err != nil {
		return domain.User{}, err
	}
	return a.users.CreateUser(ctx, email, string(hash))
}

func (a *Auth) Login(ctx context.Context, email, password string) (string, int, error) {
	email, ok := normalizeEmail(email)
	if !ok || password == "" || len(password) > maxPasswordBytes || strings.ContainsRune(password, 0) {
		return "", 0, domain.ErrInvalidCredentials
	}
	user, err := a.users.UserByEmail(ctx, email)
	if errors.Is(err, domain.ErrUserNotFound) {
		// Compare a hash even for an unknown email to keep login timing similar
		_ = bcrypt.CompareHashAndPassword(a.dummyHash, []byte(password))
		return "", 0, domain.ErrInvalidCredentials
	}
	if err != nil {
		return "", 0, err
	}
	if err := bcrypt.CompareHashAndPassword([]byte(user.PasswordHash), []byte(password)); err != nil {
		if errors.Is(err, bcrypt.ErrMismatchedHashAndPassword) {
			return "", 0, domain.ErrInvalidCredentials
		}
		return "", 0, err
	}
	now := time.Now()
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.RegisteredClaims{
		Issuer:    accessTokenIssuer,
		Subject:   user.ID,
		IssuedAt:  jwt.NewNumericDate(now),
		ExpiresAt: jwt.NewNumericDate(now.Add(accessTokenLifetime)),
	})
	signed, err := token.SignedString(a.signingKey)
	return signed, int(accessTokenLifetime.Seconds()), err
}

func (a *Auth) VerifyAccessToken(rawToken string) (string, error) {
	claims := &jwt.RegisteredClaims{}
	token, err := jwt.ParseWithClaims(rawToken, claims, func(*jwt.Token) (any, error) {
		return a.signingKey, nil
	}, jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}),
		jwt.WithIssuer(accessTokenIssuer), jwt.WithExpirationRequired(), jwt.WithIssuedAt())
	if err != nil || !token.Valid || claims.Subject == "" {
		return "", domain.ErrInvalidCredentials
	}
	return claims.Subject, nil
}

func (a *Auth) Profile(ctx context.Context, userID string) (domain.User, error) {
	return a.users.UserByID(ctx, userID)
}

func normalizeEmail(email string) (string, bool) {
	email = strings.TrimSpace(email)
	if len(email) > 254 {
		return "", false
	}
	address, err := mail.ParseAddress(email)
	if err != nil || address.Address != email || address.Name != "" {
		return "", false
	}
	return strings.ToLower(email), true
}
