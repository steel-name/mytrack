export interface Env {
  DB: D1Database;
}

export interface AuthenticatedUser {
  id: string;
  name: string;
  email: string;
  sessionId: string;
}

export interface AuthenticatedDevice {
  id: string;
  userId: string;
  deviceUuid: string;
  deviceName: string;
  status: string;
  credentialId: string;
}
