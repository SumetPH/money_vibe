-- Only for fresh projects with managed Neon Auth, never for imported identities.
BEGIN;
ALTER TABLE mv_private.users ADD CONSTRAINT managed_identity
  FOREIGN KEY (id) REFERENCES neon_auth."user"(id) ON DELETE CASCADE;
COMMIT;
