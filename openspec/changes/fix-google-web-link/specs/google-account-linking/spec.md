## ADDED Requirements
### Requirement: Explicit Google linking on web
Web settings SHALL use a Google ID token with the signed-in Neon account and confirm the link from the server.
#### Scenario: Existing account links
- **WHEN** the user chooses Google and Neon confirms the method
- **THEN** the same account displays Google as linked without navigating to an OAuth callback
#### Scenario: Invalid or cancelled selection
- **WHEN** selection is cancelled, the credential is empty or the active user changed
- **THEN** no link request is sent
#### Scenario: Request or verification fails
- **WHEN** Neon rejects the request, is offline or does not confirm the method
- **THEN** the app does not report a successful link
#### Scenario: Standard sign-in
- **WHEN** a signed-out user selects Google
- **THEN** the existing Neon web sign-in redirect remains available
