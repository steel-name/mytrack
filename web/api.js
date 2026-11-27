export class ApiClient {
  constructor() {
    this.baseUrl = localStorage.getItem("mytrack_api_url") || "https://mytrack-api.mytrack-backend.workers.dev";
    this.token = localStorage.getItem("mytrack_user_token") || "";
  }

  setConfig(baseUrl, token) {
    this.baseUrl = baseUrl.replace(/\/+$/, "");
    this.token = token;
    localStorage.setItem("mytrack_api_url", this.baseUrl);
    if (token) {
      localStorage.setItem("mytrack_user_token", token);
    } else {
      localStorage.removeItem("mytrack_user_token");
    }
  }

  clearSession() {
    this.token = "";
    localStorage.removeItem("mytrack_user_token");
  }

  async request(path, options = {}) {
    const headers = {
      ...(options.body ? { "Content-Type": "application/json" } : {}),
      ...(this.token ? { Authorization: `Bearer ${this.token}` } : {}),
      ...(options.headers || {}),
    };

    const res = await fetch(`${this.baseUrl}${path}`, {
      ...options,
      headers,
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const err = new Error(data.error || `Request failed (${res.status})`);
      err.status = res.status;
      throw err;
    }
    return data;
  }

  login(email, password) {
    return this.request("/api/auth/login", {
      method: "POST",
      body: JSON.stringify({ email, password }),
    });
  }

  register(name, email, password) {
    return this.request("/api/auth/register", {
      method: "POST",
      body: JSON.stringify({ name, email, password }),
    });
  }

  logout() {
    return this.request("/api/auth/logout", { method: "POST" });
  }

  getMe() {
    return this.request("/api/auth/me");
  }

  getDashboardOverview() {
    return this.request("/api/dashboard/overview");
  }

  registerDevice(payload) {
    return this.request("/api/devices", {
      method: "POST",
      body: JSON.stringify(payload),
    });
  }

  updateDeviceSettings(deviceId, settings) {
    return this.request(`/api/devices/${deviceId}/settings`, {
      method: "PUT",
      body: JSON.stringify(settings),
    });
  }

  revokeDevice(deviceId) {
    return this.request(`/api/devices/${deviceId}/revoke`, { method: "POST" });
  }

  deleteDevice(deviceId) {
    return this.request(`/api/devices/${deviceId}`, { method: "DELETE" });
  }

  getDeviceHistory(deviceId, { date, limit = 100, offset = 0 } = {}) {
    const params = new URLSearchParams({
      limit: String(limit),
      offset: String(offset),
      order: "asc",
    });
    if (date) params.set("date", date);
    return this.request(`/api/devices/${deviceId}/history?${params.toString()}`);
  }
}
