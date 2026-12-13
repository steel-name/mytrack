/**
 * Manual User Provisioning List for MYTRACKER
 *
 * Add user accounts manually here, then sync to D1:
 *   cd backend
 *   npm run users:sync:remote   (for production Cloudflare D1)
 *   npm run users:sync:local    (for local Wrangler D1)
 *
 * Passwords must be at least 8 characters.
 */
export const MANUAL_USERS = [
  Example:
  {
    name: "Admin",
    email: "admin@mytracker.app",
    password: "ChangeThisPassword123!",
  },
];
