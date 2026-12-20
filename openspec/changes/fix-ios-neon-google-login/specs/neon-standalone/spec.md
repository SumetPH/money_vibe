## ADDED Requirements
### Requirement: Google login on iOS
The application SHALL complete a Neon Google redirect on iOS before reporting a signed-in user.
#### Scenario: Successful authentication
- **WHEN** the Google callback for the active attempt supplies a verifier and Neon confirms a user and session
- **THEN** the app exposes that user and persists only the session cookie
#### Scenario: Unexpected responses
- **WHEN** the initial URL is untrusted, the challenge is missing, the verifier is empty or the user session is invalid
- **THEN** the app refuses login without persisting the response
#### Scenario: Cancelled or interrupted authentication
- **WHEN** the user cancels, the network fails, or the login times out
- **THEN** the app releases the listener and allows retry
#### Scenario: Explicit account linking
- **WHEN** Neon returns account_not_linked
- **THEN** the app directs the user to link Google from their original account
