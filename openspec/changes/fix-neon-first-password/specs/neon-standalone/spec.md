## ADDED Requirements
### Requirement: First password for social accounts
Settings SHALL use email OTP to establish the first password without calling a server-only setter.
#### Scenario: No credential
- **WHEN** a signed-in user without a password chooses password setup
- **THEN** request a code for their session email and accept a new password with that code
#### Scenario: Successful setup
- **WHEN** Neon accepts the code and password
- **THEN** refresh linked methods for the same signed-in account
#### Scenario: Invalid code
- **WHEN** Neon rejects the code
- **THEN** allow retry without marking credentials as linked
#### Scenario: Existing password
- **WHEN** a credential exists
- **THEN** require the current password to change it
