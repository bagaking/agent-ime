# Constitution

Created: 2026-05-03

## Product Principles

1. The product target is a complete macOS input method.
2. The core value is cross-application configurable subcommand templates.
3. Smart candidate suggestions must work for exact and partial trigger input.
4. Template commit behavior must support composed output, not only static replacement.
5. Voice input is deferred until the template IME is reliable.
6. Future context awareness must be designed as an extension point, not hard-coded into the first slice.

## Engineering Principles

1. Keep the core engine testable without macOS APIs.
2. Use Swift/InputMethodKit for the macOS IME host.
3. Use Rust for template models, matching, expansion, persistence, and tests.
4. Treat release packaging as part of the product.
5. Prefer deterministic tests over UI-only validation.
6. Keep commits small and clear enough to serve as the learning path.

## Release Principles

1. Development builds may be unsigned or ad-hoc signed.
2. A stable public release package must document signing, notarization, installation, and rollback.
3. Packaging scripts must be reproducible from a clean checkout.
4. User data and template configuration must survive app updates.

