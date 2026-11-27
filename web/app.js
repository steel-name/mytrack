import { ApiClient } from "./api.js";

const api = new ApiClient();
let authMode = "login";
let map = null;
let markersLayer = null;
let historyMap = null;
let historyLayer = null;
let historyOffset = 0;
const HISTORY_LIMIT = 100;
let devices = [];
let selectedDeviceId = null;
let refreshTimer = null;

// DOM elements
const authView = document.getElementById("auth-view");
const appView = document.getElementById("app-view");
const tabLogin = document.getElementById("tab-login");
const tabRegister = document.getElementById("tab-register");
const nameField = document.getElementById("name-field");
const authForm = document.getElementById("auth-form");
const authSubmit = document.getElementById("auth-submit");
const authError = document.getElementById("auth-error");
const apiBaseInput = document.getElementById("api-base-url");

const userEmailEl = document.getElementById("user-email");
const sumTotalEl = document.getElementById("sum-total");
const sumOnlineEl = document.getElementById("sum-online");
const sumOfflineEl = document.getElementById("sum-offline");
const deviceListEl = document.getElementById("device-list");
const deviceDetailsEl = document.getElementById("device-details");
const lastRefreshEl = document.getElementById("last-refresh");
const autoRefreshToggle = document.getElementById("auto-refresh-toggle");

const livePanel = document.getElementById("live-panel");
const historyPanel = document.getElementById("history-panel");
const viewTitle = document.getElementById("view-title");

const deviceModal = document.getElementById("device-modal");
const registerDeviceForm = document.getElementById("register-device-form");
const devRegError = document.getElementById("dev-reg-error");
const devTokenResult = document.getElementById("dev-token-result");
const devTokenValue = document.getElementById("dev-token-value");

apiBaseInput.value = api.baseUrl;

function formatTime(iso) {
  if (!iso) return "Never";
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "Unknown" : d.toLocaleString();
}

function formatBool(val, trueLabel = "Yes", falseLabel = "No") {
  if (val === null || val === undefined) return "Unknown";
  return val ? trueLabel : falseLabel;
}

function escapeHtml(str) {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function initMap() {
  if (map) return;
  map = L.map("map").setView([-6.2, 106.8], 12);
  L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
    maxZoom: 19,
    attribution: "&copy; OpenStreetMap contributors",
  }).addTo(map);
  markersLayer = L.layerGroup().addTo(map);
}

function setAuthMode(mode) {
  authMode = mode;
  tabLogin.classList.toggle("active", mode === "login");
  tabRegister.classList.toggle("active", mode === "register");
  nameField.classList.toggle("hidden", mode === "login");
  authSubmit.textContent = mode === "login" ? "Sign In" : "Create Account";
  authError.classList.add("hidden");
}

tabLogin.addEventListener("click", () => setAuthMode("login"));
tabRegister.addEventListener("click", () => setAuthMode("register"));

authForm.addEventListener("submit", async (e) => {
  e.preventDefault();
  authError.classList.add("hidden");
  const baseUrl = apiBaseInput.value.trim();
  const email = document.getElementById("auth-email").value.trim();
  const password = document.getElementById("auth-password").value;
  const name = document.getElementById("auth-name").value.trim();

  api.setConfig(baseUrl, "");

  try {
    const res =
      authMode === "login"
        ? await api.login(email, password)
        : await api.register(name, email, password);

    api.setConfig(baseUrl, res.token);
    await enterDashboard(res.user);
  } catch (err) {
    authError.textContent = err.message;
    authError.classList.remove("hidden");
  }
});

document.getElementById("logout-btn").addEventListener("click", async () => {
  try {
    await api.logout();
  } catch (_) {
    // ignore
  }
  stopAutoRefresh();
  api.clearSession();
  appView.classList.add("hidden");
  authView.classList.remove("hidden");
});

document.querySelectorAll(".nav-btn").forEach((btn) => {
  btn.addEventListener("click", () => {
    document.querySelectorAll(".nav-btn").forEach((b) => b.classList.remove("active"));
    btn.classList.add("active");
    const target = btn.dataset.view;
    livePanel.classList.toggle("hidden", target !== "live");
    historyPanel.classList.toggle("hidden", target !== "history");
    viewTitle.textContent = target === "live" ? "Live Location" : "Location History";
    if (target === "live" && map) {
      setTimeout(() => map.invalidateSize(), 50);
    }
    if (target === "history") {
      initHistoryMap();
      populateHistoryDeviceSelect();
      setTimeout(() => historyMap.invalidateSize(), 50);
    }
  });
});

document.getElementById("refresh-now-btn").addEventListener("click", () => refreshDashboard());
autoRefreshToggle.addEventListener("change", () => {
  if (autoRefreshToggle.checked) {
    startAutoRefresh();
  } else {
    stopAutoRefresh();
  }
});

function startAutoRefresh() {
  stopAutoRefresh();
  if (autoRefreshToggle.checked) {
    refreshTimer = setInterval(() => refreshDashboard(), 10000);
  }
}

function stopAutoRefresh() {
  if (refreshTimer) {
    clearInterval(refreshTimer);
    refreshTimer = null;
  }
}

async function enterDashboard(user) {
  userEmailEl.textContent = user.email;
  authView.classList.add("hidden");
  appView.classList.remove("hidden");
  initMap();
  setTimeout(() => map.invalidateSize(), 50);
  await refreshDashboard(true);
  startAutoRefresh();
}

async function refreshDashboard(fitBounds = false) {
  try {
    const data = await api.getDashboardOverview();
    devices = data.devices || [];
    sumTotalEl.textContent = data.summary?.total_devices ?? 0;
    sumOnlineEl.textContent = data.summary?.online_devices ?? 0;
    sumOfflineEl.textContent = data.summary?.offline_devices ?? 0;
    lastRefreshEl.textContent = `Updated ${new Date().toLocaleTimeString()}`;

    renderDeviceList();
    renderMapMarkers(fitBounds);
    renderDeviceDetails();
  } catch (err) {
    if (err.status === 401) {
      stopAutoRefresh();
      api.clearSession();
      appView.classList.add("hidden");
      authView.classList.remove("hidden");
    }
  }
}

function renderDeviceList() {
  if (devices.length === 0) {
    deviceListEl.innerHTML = `<p class="muted small">No devices registered yet.</p>`;
    return;
  }

  deviceListEl.innerHTML = devices
    .map((d) => {
      const badgeClass =
        d.status === "revoked"
          ? "badge-revoked"
          : d.is_online
            ? "badge-online"
            : "badge-offline";
      const badgeLabel = d.status === "revoked" ? "Revoked" : d.is_online ? "Online" : "Offline";
      const selectedClass = d.id === selectedDeviceId ? "selected" : "";
      const lastLocTime = d.latest_location ? formatTime(d.latest_location.recorded_at) : "No location";

      return `
        <div class="device-item ${selectedClass}" data-id="${escapeHtml(d.id)}">
          <div class="device-item-top">
            <strong>${escapeHtml(d.device_name)}</strong>
            <span class="badge ${badgeClass}">${badgeLabel}</span>
          </div>
          <div class="muted small">${escapeHtml(d.model || d.platform)}</div>
          <div class="muted small">${escapeHtml(lastLocTime)}</div>
        </div>
      `;
    })
    .join("");

  deviceListEl.querySelectorAll(".device-item").forEach((el) => {
    el.addEventListener("click", () => {
      selectedDeviceId = el.dataset.id;
      renderDeviceList();
      renderDeviceDetails();
      const dev = devices.find((d) => d.id === selectedDeviceId);
      if (dev?.latest_location && map) {
        map.setView([dev.latest_location.latitude, dev.latest_location.longitude], 15);
      }
    });
  });
}

function renderMapMarkers(fitBounds = false) {
  if (!markersLayer) return;
  markersLayer.clearLayers();
  const bounds = [];

  for (const d of devices) {
    if (!d.latest_location) continue;
    const { latitude, longitude, accuracy, recorded_at, is_stale } = d.latest_location;
    const statusLabel = d.is_online ? "Online" : "Offline";
    const marker = L.marker([latitude, longitude]).addTo(markersLayer);
    marker.bindPopup(
      `<strong>${escapeHtml(d.device_name)}</strong><br/>
       Status: ${statusLabel}${is_stale ? " (Stale)" : ""}<br/>
       Accuracy: ${accuracy != null ? `${accuracy.toFixed(1)} m` : "Unknown"}<br/>
       Updated: ${escapeHtml(formatTime(recorded_at))}`,
    );
    marker.on("click", () => {
      selectedDeviceId = d.id;
      renderDeviceList();
      renderDeviceDetails();
    });
    bounds.push([latitude, longitude]);
  }

  if (fitBounds && bounds.length > 0) {
    map.fitBounds(bounds, { padding: [40, 40], maxZoom: 15 });
  }
}

function renderDeviceDetails() {
  const dev = devices.find((d) => d.id === selectedDeviceId);
  if (!dev) {
    deviceDetailsEl.innerHTML = `<div class="empty-state"><p class="muted">Select a device to inspect details and settings.</p></div>`;
    return;
  }

  const loc = dev.latest_location;
  const st = dev.latest_status;
  const cfg = dev.settings;

  deviceDetailsEl.innerHTML = `
    <div class="detail-section">
      <h3>${escapeHtml(dev.device_name)}</h3>
      <div class="kv-row"><span class="muted">Status</span><span>${dev.status === "revoked" ? "Revoked" : dev.is_online ? "Online" : "Offline"}</span></div>
      <div class="kv-row"><span class="muted">UUID</span><span class="small">${escapeHtml(dev.device_uuid)}</span></div>
      <div class="kv-row"><span class="muted">Model</span><span>${escapeHtml([dev.manufacturer, dev.model].filter(Boolean).join(" ") || "Unknown")}</span></div>
      <div class="kv-row"><span class="muted">Last Sync</span><span>${escapeHtml(formatTime(dev.last_seen_at))}</span></div>
    </div>

    <div class="detail-section">
      <h3>Current Location</h3>
      ${
        loc
          ? `
            <div class="kv-row"><span class="muted">Latitude</span><span>${loc.latitude.toFixed(6)}</span></div>
            <div class="kv-row"><span class="muted">Longitude</span><span>${loc.longitude.toFixed(6)}</span></div>
            <div class="kv-row"><span class="muted">Accuracy</span><span>${loc.accuracy != null ? `${loc.accuracy.toFixed(1)} m` : "Unknown"}</span></div>
            <div class="kv-row"><span class="muted">Recorded</span><span>${escapeHtml(formatTime(loc.recorded_at))}${loc.is_stale ? " (Stale)" : ""}</span></div>
          `
          : `<p class="muted small">No location reported yet.</p>`
      }
    </div>

    <div class="detail-section">
      <h3>Device Health</h3>
      ${
        st
          ? `
            <div class="kv-row"><span class="muted">Battery</span><span>${st.battery_level != null ? `${st.battery_level}%` : "Unknown"}</span></div>
            <div class="kv-row"><span class="muted">Charging</span><span>${formatBool(st.is_charging)}</span></div>
            <div class="kv-row"><span class="muted">Internet</span><span>${formatBool(st.internet_connected, "Connected", "Disconnected")}</span></div>
            <div class="kv-row"><span class="muted">GPS</span><span>${formatBool(st.gps_enabled, "Enabled", "Disabled")}</span></div>
          `
          : `<p class="muted small">No status reported yet.</p>`
      }
    </div>

    <div class="detail-section">
      <h3>Tracking Settings</h3>
      <form id="settings-form" class="stack">
        <label class="checkbox-inline small">
          <input id="cfg-enabled" type="checkbox" ${cfg.tracking_enabled ? "checked" : ""} />
          Tracking Enabled
        </label>
        <label class="checkbox-inline small">
          <input id="cfg-high-acc" type="checkbox" ${cfg.high_accuracy ? "checked" : ""} />
          High Accuracy Mode
        </label>
        <label class="field">
          <span>Update Interval (seconds)</span>
          <input id="cfg-interval" type="number" min="5" max="3600" value="${cfg.update_interval}" />
        </label>
        <button class="btn btn-primary btn-sm" type="submit">Save Settings</button>
      </form>
    </div>

    <div class="detail-section">
      <h3>Access Control</h3>
      <div class="row-2">
        <button id="revoke-dev-btn" class="btn btn-secondary btn-sm" type="button">Revoke Token</button>
        <button id="delete-dev-btn" class="btn btn-danger btn-sm" type="button">Delete Device</button>
      </div>
    </div>
  `;

  document.getElementById("settings-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    await api.updateDeviceSettings(dev.id, {
      tracking_enabled: document.getElementById("cfg-enabled").checked,
      high_accuracy: document.getElementById("cfg-high-acc").checked,
      update_interval: Number(document.getElementById("cfg-interval").value),
    });
    await refreshDashboard();
  });

  document.getElementById("revoke-dev-btn").addEventListener("click", async () => {
    await api.revokeDevice(dev.id);
    await refreshDashboard();
  });

  document.getElementById("delete-dev-btn").addEventListener("click", async () => {
    await api.deleteDevice(dev.id);
    selectedDeviceId = null;
    await refreshDashboard();
  });
}

// Device Registration Modal
document.getElementById("open-register-device").addEventListener("click", () => {
  devRegError.classList.add("hidden");
  devTokenResult.classList.add("hidden");
  registerDeviceForm.reset();
  document.getElementById("dev-uuid").value = crypto.randomUUID();
  deviceModal.classList.remove("hidden");
});

document.getElementById("close-device-modal").addEventListener("click", () => {
  deviceModal.classList.add("hidden");
});

registerDeviceForm.addEventListener("submit", async (e) => {
  e.preventDefault();
  devRegError.classList.add("hidden");
  try {
    const res = await api.registerDevice({
      device_name: document.getElementById("dev-name").value.trim(),
      device_uuid: document.getElementById("dev-uuid").value.trim(),
      manufacturer: document.getElementById("dev-manufacturer").value.trim() || undefined,
      model: document.getElementById("dev-model").value.trim() || undefined,
      platform: "android",
    });
    devTokenValue.textContent = res.device_token;
    devTokenResult.classList.remove("hidden");
    selectedDeviceId = res.device.id;
    await refreshDashboard(true);
  } catch (err) {
    devRegError.textContent = err.message;
    devRegError.classList.remove("hidden");
  }
});

// Auto-restore session if token exists
(async function bootstrap() {
  if (!api.token) return;
  try {
    const me = await api.getMe();
    await enterDashboard(me.user);
  } catch {
    api.clearSession();
  }
})();

// Location History (Phase 5)
const historyDeviceSelect = document.getElementById("history-device-select");
const historyDateInput = document.getElementById("history-date-input");
const historySummary = document.getElementById("history-summary");
const historyTimeline = document.getElementById("history-timeline");
const historyPrevBtn = document.getElementById("history-prev-btn");
const historyNextBtn = document.getElementById("history-next-btn");

historyDateInput.value = new Date().toISOString().slice(0, 10);

function initHistoryMap() {
  if (historyMap) return;
  historyMap = L.map("history-map").setView([-6.2, 106.8], 12);
  L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
    maxZoom: 19,
    attribution: "&copy; OpenStreetMap contributors",
  }).addTo(historyMap);
  historyLayer = L.layerGroup().addTo(historyMap);
}

function populateHistoryDeviceSelect() {
  const prev = historyDeviceSelect.value || selectedDeviceId;
  historyDeviceSelect.innerHTML = devices
    .map((d) => `<option value="${escapeHtml(d.id)}">${escapeHtml(d.device_name)}</option>`)
    .join("");
  if (prev && devices.some((d) => d.id === prev)) {
    historyDeviceSelect.value = prev;
  }
}

async function loadHistory(offset = 0) {
  const deviceId = historyDeviceSelect.value;
  if (!deviceId) return;
  historyOffset = offset;
  const date = historyDateInput.value;

  const data = await api.getDeviceHistory(deviceId, {
    date,
    limit: HISTORY_LIMIT,
    offset: historyOffset,
  });

  const points = data.points || [];
  const { total, has_more } = data.pagination;

  historyPrevBtn.disabled = historyOffset === 0;
  historyNextBtn.disabled = !has_more;
  historySummary.textContent =
    total === 0
      ? "0 points found"
      : `Showing ${historyOffset + 1}–${historyOffset + points.length} of ${total} points`;

  historyLayer.clearLayers();
  if (points.length === 0) {
    historyTimeline.innerHTML = `<p class="muted small">No location points recorded for this date.</p>`;
    return;
  }

  const latLngs = points.map((p) => [p.latitude, p.longitude]);
  L.polyline(latLngs, { color: "#0f172a", weight: 3 }).addTo(historyLayer);

  points.forEach((p, idx) => {
    const marker = L.circleMarker([p.latitude, p.longitude], {
      radius: idx === 0 || idx === points.length - 1 ? 6 : 4,
      color: idx === 0 ? "#15803d" : idx === points.length - 1 ? "#b91c1c" : "#0f172a",
      fillOpacity: 0.9,
    }).addTo(historyLayer);
    marker.bindPopup(
      `<strong>${escapeHtml(formatTime(p.recorded_at))}</strong><br/>
       ${p.latitude.toFixed(6)}, ${p.longitude.toFixed(6)}<br/>
       Accuracy: ${p.accuracy != null ? `${p.accuracy.toFixed(1)} m` : "Unknown"}`,
    );
  });

  historyMap.fitBounds(latLngs, { padding: [30, 30], maxZoom: 16 });

  historyTimeline.innerHTML = points
    .map(
      (p) => `
      <div class="timeline-item" data-lat="${p.latitude}" data-lng="${p.longitude}">
        <div><strong>${escapeHtml(formatTime(p.recorded_at))}</strong></div>
        <div class="muted">${p.latitude.toFixed(5)}, ${p.longitude.toFixed(5)}</div>
        <div class="muted small">Accuracy: ${p.accuracy != null ? `${p.accuracy.toFixed(1)} m` : "Unknown"}</div>
      </div>
    `,
    )
    .join("");

  historyTimeline.querySelectorAll(".timeline-item").forEach((el) => {
    el.addEventListener("click", () => {
      historyMap.setView([Number(el.dataset.lat), Number(el.dataset.lng)], 17);
    });
  });
}

document.getElementById("history-load-btn").addEventListener("click", () => loadHistory(0));
historyPrevBtn.addEventListener("click", () => loadHistory(Math.max(0, historyOffset - HISTORY_LIMIT)));
historyNextBtn.addEventListener("click", () => loadHistory(historyOffset + HISTORY_LIMIT));
