package postgres

import (
	"context"
	"database/sql"
	"errors"

	"github.com/maket12/nomad-stay/backend/internal/domain"
)

func (s *Store) CreateUser(ctx context.Context, email, passwordHash string) (domain.User, error) {
	var user domain.User
	err := s.db.QueryRowContext(ctx, `
		INSERT INTO users (email, password_hash) VALUES ($1, $2)
		ON CONFLICT (lower(email)) DO NOTHING
		RETURNING id, email
	`, email, passwordHash).Scan(&user.ID, &user.Email)
	if errors.Is(err, sql.ErrNoRows) {
		return domain.User{}, domain.ErrEmailTaken
	}
	return user, err
}

func (s *Store) UserByEmail(ctx context.Context, email string) (domain.User, error) {
	var user domain.User
	err := s.db.QueryRowContext(ctx, `
		SELECT id, email, password_hash FROM users WHERE lower(email) = lower($1)
	`, email).Scan(&user.ID, &user.Email, &user.PasswordHash)
	if errors.Is(err, sql.ErrNoRows) {
		return domain.User{}, domain.ErrUserNotFound
	}
	return user, err
}

func (s *Store) UserByID(ctx context.Context, userID string) (domain.User, error) {
	var user domain.User
	err := s.db.QueryRowContext(ctx, `SELECT id, email FROM users WHERE id = $1`, userID).Scan(&user.ID, &user.Email)
	if errors.Is(err, sql.ErrNoRows) {
		return domain.User{}, domain.ErrUserNotFound
	}
	return user, err
}
