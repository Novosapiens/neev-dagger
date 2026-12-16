// Package main is a tiny Dagger module that neev-dagger's tests call.
// Each function exercises one behavior of the plugin.
package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"

	"dagger/fixture/internal/dagger"
)

type Fixture struct {
	// Greeting set through the constructor, to test module_args.
	Greeting string
}

func New(
	// +default="hello"
	greeting string,
) *Fixture {
	return &Fixture{Greeting: greeting}
}

// Hello returns a greeting, to test function and args.
func (m *Fixture) Hello(name string) string {
	return fmt.Sprintf("%s, %s", m.Greeting, name)
}

// Fail exits with the given status, to test failures.
func (m *Fixture) Fail(
	ctx context.Context,
	// +default=3
	code int,
) (string, error) {
	return dag.Container().From("alpine:3.21").
		WithExec([]string{"sh", "-c", fmt.Sprintf("echo failing on purpose; exit %d", code)}).
		Stdout(ctx)
}

// CheckSecret passes only when the secret's SHA-256 is wantSha256.
// It never prints the secret, and the test never passes it in the clear.
func (m *Fixture) CheckSecret(ctx context.Context, token *dagger.Secret, wantSha256 string) (string, error) {
	got, err := token.Plaintext(ctx)
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256([]byte(got))
	if hex.EncodeToString(sum[:]) != wantSha256 {
		return "", fmt.Errorf("secret did not match")
	}
	return "secret ok", nil
}

// Report returns a folder holding a result file and an exit-code file,
// to test export and exit_code_file.
func (m *Fixture) Report(
	// +default=0
	code int,
) *dagger.Directory {
	return dag.Directory().
		WithNewFile("result.txt", "report\n").
		WithNewFile("exit-code", fmt.Sprintf("%d\n", code))
}
