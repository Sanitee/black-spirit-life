"use strict";
let fishingActivity;

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const API_TOKEN_HEADER = "X-BSL-API-Token";
const API_TOKEN = new URLSearchParams(window.location.hash.replace(/^#/, "")).get("apiToken") || "";

const state = {
  data: null,
  zones: [],
  nodes: [],
  fish: [],
  zoneByRgb: new Map(),
  fishById: new Map(),
  mapFishNames: [],
  mapFishSuggestions: [],
  mapFishSuggestionIndex: -1,
  mapFishGroups: [],
  mapFishItemId: null,
  mapFishQueryKey: "",
  mapGrades: new Set(),
  method: { map: "rod", capture: "rod", stats: "rod" },
  captureEquipment: { rod: "Balenos Rod", harpoon: "Thin Harpoon" },
  fishingProfiles: [],
  legacyMigration: null,
  activeProfileId: "",
  profileEditingId: "",
  profileEditorBaseline: null,
  captureProfileId: "",
  captureAutoFishingReductionPercent: 0,
  captureTimeMode: "duration",
  timePicker: { target: "", stage: "hour", hour: 0, minute: 0, pendingDate: null },
  editingSessionId: "",
  captureInProgress: false,
  editingProfileDetached: false,
  captureLocation: null,
  captureLastValidLocation: null,
  captureSuggestions: [],
  captureSuggestionIndex: -1,
  pendingMapLocation: null,
  mapPointRequestId: 0,
  files: [],
  review: null,
  sessions: [],
  journalFilters: { mode: "catches", from: "", to: "", status: "all" },
  calendarDay: null,
  calendarView: "month",
  salePlanner: { sessionId: "", offers: [], selected: 0 },
  saleOriginReference: [],
  saleChannelSettings: null,
  statsSelected: null,
  statsLocation: null,
  statsSuggestions: [],
  statsSuggestionIndex: -1,
  selectedZone: null,
  selectedPoint: null,
  filteredZones: [],
  hoveredZone: null,
  spotRequestId: 0,
  regionVisible: false,
  regionOpacityPercent: 35,
  uiOpacityPercent: 60,
  settlementVisible: true,
  map: {
    width: 11560,
    height: 10540,
    tileSize: 512,
    scale: .1,
    minScale: .06,
    maxScale: 3.2,
    offsetX: 0,
    offsetY: 0,
    drag: null,
    tileLevel: null,
    displayedLevel: null,
    overviewReady: false,
    detailBaseReady: false,
    overviewExpected: 0,
    overviewTiles: new Map(),
    fallbackTiles: new Map(),
    tiles: new Map(),
    regionTiles: new Map(),
    highlightTiles: new Map(),
    worldTransform: null,
    visibleFrame: null,
  },
};

const TOOL_ITEMS = Object.freeze({
  "Balenos Rod": { icon: 16162, shortLabel: "Balenos", gradeClass: "grade-high-quality" },
  "Triple-Float Rod": { icon: 16153, shortLabel: "Triple-Float", gradeClass: "grade-rare" },
  "Thin Harpoon": { icon: 16154, shortLabel: "Thin", gradeClass: "grade-general" },
  "Thick Harpoon": { icon: 16155, shortLabel: "Thick", gradeClass: "grade-high-quality" },
  "Manos Harpoon": { icon: 16478, shortLabel: "Manos", gradeClass: "grade-high-quality" },
});
const MAX_SESSION_MINUTES = 7 * 24 * 60;
const TRADE_WAYPOINT_IDS = Object.freeze([1, 61, 301, 601, 604, 608, 1101, 1301, 1380, 1623, 1649, 1691, 1750, 1785, 1834, 1852, 1853, 1858, 2001, 2052]);
const SETTLEMENT_PRIORITY = new Map(Object.freeze([
  "Velia", "Heidel", "Calpheon City", "Altinova", "Valencia City", "Seoul", "Grána", "Duvencrune", "O'draxxia", "Eilton", "Asparkan", "Hakinza Sanctuary", "Oquilla's Eye",
  "Bukpo", "Nampo's Moodle Village", "Nopsae's Byeot County", "Olvia", "Port Epheria", "Shakatu", "Arehaza", "Tarif", "Old Wisdom Tree", "Velandir", "Yukjo Street", "Iliya Island",
].map((name, index) => [name, 1000 - index])));
const WORLD_UNITS_PER_DISTANCE_PERCENT = 14705;

const els = {};
let toastTimer = 0;
let mapRenderFrame = 0;
let mapPanFrame = 0;
let mapWheelFrame = 0;
let pendingMapWheel = null;
let captureDragDepth = 0;

const DESKTOP_CONTENT_WIDTH = 1440;
const UI_OPACITY_STORAGE_KEY = "fish-companion-ui-opacity";
const UI_OPACITY_STORAGE_VERSION_KEY = "fish-companion-ui-opacity-version";
const UI_OPACITY_STORAGE_VERSION = "1";
const UI_TRANSPARENCY_STORAGE_KEY = "fish-companion-ui-transparency";
const UI_TRANSPARENCY_STORAGE_VERSION_KEY = "fish-companion-ui-transparency-version";
const UI_TRANSPARENCY_STORAGE_VERSION = "2";
const UI_TRANSPARENCY_LEGACY_MAX = 40;
const UI_OPACITY_MIN = 0;
const UI_OPACITY_MAX = 100;
const UI_OPACITY_DEFAULT = 60;
const UI_MATERIAL_OPACITY_FLOOR = .02;
let desktopScalingInitialized = false;
let desktopScalingObserver = null;
let desktopScalingFrame = 0;

function desktopLayoutMetrics(width, height) {
  const viewWidth = Number(width);
  const viewHeight = Number(height);
  if (!Number.isFinite(viewWidth) || !Number.isFinite(viewHeight) || viewWidth <= 0 || viewHeight <= 0) return null;
  const scale = Math.min(1, viewWidth / DESKTOP_CONTENT_WIDTH);
  return { scale, logicalWidth: Math.max(DESKTOP_CONTENT_WIDTH, viewWidth), logicalHeight: viewHeight / scale };
}

function desktopContentPages() {
  return typeof els.app?.querySelectorAll === "function" ? [...els.app.querySelectorAll(".content-page")] : [];
}

function setDesktopLayoutProperty(node, property, value) {
  if (typeof node?.style?.setProperty !== "function") return;
  if (node.style.getPropertyValue?.(property) !== value) node.style.setProperty(property, value);
}

function updateDesktopScaling() {
  const app = els.app;
  if (!app) return;
  const header = app.querySelector?.(".app-header");
  const headerMetrics = desktopLayoutMetrics(app.clientWidth, 68);
  if (header && headerMetrics) {
    setDesktopLayoutProperty(header, "--header-scale", String(headerMetrics.scale));
    setDesktopLayoutProperty(header, "--header-width", `${headerMetrics.logicalWidth}px`);
  }
  // Read page height after the header's zoom is applied. Hidden pages report
  // zero dimensions and retain their draft/UI state until they are shown.
  for (const page of desktopContentPages()) {
    const metrics = desktopLayoutMetrics(page.clientWidth, page.clientHeight);
    if (!metrics) continue;
    setDesktopLayoutProperty(page, "--content-scale", String(metrics.scale));
    setDesktopLayoutProperty(page, "--content-view-height", `${metrics.logicalHeight}px`);
  }
}

function scheduleDesktopScaling() {
  if (desktopScalingFrame) return;
  if (typeof window.requestAnimationFrame !== "function") {
    updateDesktopScaling();
    return;
  }
  desktopScalingFrame = window.requestAnimationFrame(() => {
    desktopScalingFrame = 0;
    updateDesktopScaling();
  });
}

function initializeDesktopScaling() {
  if (!els.app) return;
  updateDesktopScaling();
  if (desktopScalingInitialized) return;
  desktopScalingInitialized = true;
  if (typeof ResizeObserver === "function") {
    desktopScalingObserver = new ResizeObserver(scheduleDesktopScaling);
    desktopScalingObserver.observe(els.app);
    desktopContentPages().forEach(page => desktopScalingObserver.observe(page));
  }
  window.addEventListener?.("resize", scheduleDesktopScaling);
}

function cacheElements() {
  [
    "app", "boot", "bootText", "sourceState", "profileButton", "profileButtonTool", "profileButtonName", "profileModal", "profileClose", "profileNew", "profileList", "profileMigrationNotice", "profileMigrationTitle", "profileMigrationSummary", "profileMigrationPath", "profileMigrationCopy", "profileForm", "profileName", "profileActiveBadge", "profileMethod", "profileEquipment", "profileEquipmentText", "profileEquipmentOptions", "profileMastery", "profileFishingRank", "profileFishingLevel", "profileAutoDelayField", "profileAutoReductionPercent", "profileAutoDelay", "profileTradingRank", "profileTradingLevel", "profileBargainPreview", "profileNotes", "profileDelete", "profileCancel", "profileSave", "mapTools", "mapViewport", "mapVisibleFrame", "mapWorld", "overviewLayer", "fallbackLayer", "tileLayer", "regionLayer", "zoneHighlightLayer", "spotPointLayer", "settlementLayer", "mapPin", "captureMapPrompt", "captureMapPromptText", "cancelCaptureMap",
    "page-map", "mapSearch", "mapFishSuggestions", "mapRank", "mapRankExperimental", "mapMoneyExplainer", "mapDepth", "mapNoRelic", "mapResultCount", "mapAccuracyNote", "mapResults", "mapResetFilters", "uiOpacity", "uiOpacityValue", "regionToggle", "regionOpacity", "regionOpacityValue", "regionOpacityControl", "mapExpand", "settlementToggle",
    "spotDrawer", "zoomIn", "zoomOut", "zoomHome", "haulPageTitle", "haulPageDescription", "cancelHaulEdit", "haulForm", "haulSpot", "haulLocationCombobox", "haulLocationSuggestions", "haulMapButton", "haulLocationMessage", "haulStyle", "haulMastery", "haulKeep",
    "haulProfileSelect", "haulProfilePreview", "haulProfileManage", "fishingMetrics", "haulResourceLevel", "haulAutoDelayField", "haulAutoDelay", "haulAutoReductionLabel",
    "haulTimeMode", "haulDurationPanel", "haulRangePanel", "haulHours", "haulMinutes", "haulDurationCalculated", "haulStartDate", "haulStartTime", "haulStartTimeButton", "haulStartTimeLabel", "haulEndDate", "haulEndTime", "haulEndTimeButton", "haulEndTimeLabel", "haulExcludedHours", "haulExcludedMinutes", "haulRangeCalculated", "timePickerBackdrop", "timePicker", "timePickerTitle", "timePickerClose", "timePickerHour", "timePickerMinute", "timePickerDial", "timePickerNumbers", "timePickerCancel", "timePickerNow", "timePickerDone", "rodGear", "harpoonGear", "tankFiles", "dropZone", "fileList", "scanButton",
    "reviewEmpty", "reviewContent", "reviewCount", "reviewValue", "reviewCoverage", "reviewConfidence", "recognizedFish", "manualFish",
    "manualAddButton", "haulSaleField", "haulSoldAmount", "saveHaulButton", "saveHaulLabel", "journalSummary", "journalList", "journalDateFrom", "journalDateTo", "journalStatusField", "journalStatus", "journalClearFilters", "statsProfile", "statsStyle", "statsEquipment", "statsEquipmentLabel", "statsEquipmentOptions", "statsMastery",
    "statsLocation", "statsLocationCombobox", "statsLocationClear", "statsLocationSuggestions", "statsLocationMap", "statsLocationMessage", "statsResource", "statsList", "statsDetail", "page-calendar", "calendarMonthTitle", "calendarTotals", "calendarDays", "calendarDayTitle", "calendarDaySales", "saleBackdrop", "saleModal", "saleClose", "saleTraders", "saleOffers", "saleClock", "saleFinalAmount", "saleChosenSummary", "saleDelete", "saleSave", "saleEstimate", "toast", "fishOptions"
  ].forEach(id => { els[id] = document.getElementById(id); });
  bindGroupedAmountInputs();
}

function normalizeUiOpacity(value) {
  if (value == null || String(value).trim() === "") return UI_OPACITY_DEFAULT;
  const parsed = Number(value);
  return Number.isFinite(parsed)
    ? Math.max(UI_OPACITY_MIN, Math.min(UI_OPACITY_MAX, Math.round(parsed)))
    : UI_OPACITY_DEFAULT;
}

function applyUiOpacity(value, persist = false) {
  const percent = normalizeUiOpacity(value);
  const materialOpacity = Math.max(UI_MATERIAL_OPACITY_FLOOR, percent / 100);
  const softOpacity = Math.min(1, materialOpacity * (.82 / .76));
  const controlOpacity = Math.min(1, materialOpacity * (.86 / .76));
  const solidOpacity = Math.min(1, materialOpacity * (.90 / .76));
  const effectStrength = Math.min(1, materialOpacity / .76);
  const hoverOpacity = Math.max(.16, controlOpacity);
  const hoverStrongOpacity = Math.max(.20, solidOpacity);
  const selectedOpacity = Math.max(.24, controlOpacity);
  const selectedStrongOpacity = Math.max(.30, solidOpacity);
  state.uiOpacityPercent = percent;
  if (els.uiOpacity) {
    els.uiOpacity.value = String(percent);
    const progress = (percent - UI_OPACITY_MIN) / (UI_OPACITY_MAX - UI_OPACITY_MIN) * 100;
    els.uiOpacity.style?.setProperty?.("--range-progress", `${progress.toFixed(1)}%`);
    const valueText = percent === 0 ? "0% setting; panels barely visible" : `${percent}% opacity`;
    els.uiOpacity.setAttribute?.("aria-valuetext", valueText);
  }
  if (els.uiOpacityValue) els.uiOpacityValue.textContent = `${percent}%`;
  const rootStyle = document.documentElement?.style;
  rootStyle?.setProperty?.("--ui-surface-opacity", materialOpacity.toFixed(2));
  rootStyle?.setProperty?.("--ui-soft-opacity", softOpacity.toFixed(2));
  rootStyle?.setProperty?.("--ui-control-opacity", controlOpacity.toFixed(2));
  rootStyle?.setProperty?.("--ui-solid-opacity", solidOpacity.toFixed(2));
  rootStyle?.setProperty?.("--ui-hover-opacity", hoverOpacity.toFixed(2));
  rootStyle?.setProperty?.("--ui-hover-strong-opacity", hoverStrongOpacity.toFixed(2));
  rootStyle?.setProperty?.("--ui-selected-opacity", selectedOpacity.toFixed(2));
  rootStyle?.setProperty?.("--ui-selected-strong-opacity", selectedStrongOpacity.toFixed(2));
  rootStyle?.setProperty?.("--ui-border-opacity", (.18 * effectStrength).toFixed(3));
  rootStyle?.setProperty?.("--ui-border-strong-opacity", (.34 * effectStrength).toFixed(3));
  rootStyle?.setProperty?.("--ui-shadow-opacity", (.42 * effectStrength).toFixed(3));
  rootStyle?.setProperty?.("--ui-shadow-soft-opacity", (.24 * effectStrength).toFixed(3));
  rootStyle?.setProperty?.("--ui-shadow-deep-opacity", (.68 * effectStrength).toFixed(3));
  rootStyle?.setProperty?.("--ui-highlight-opacity", (.055 * effectStrength).toFixed(4));
  rootStyle?.setProperty?.("--ui-backdrop-opacity", (.8 * effectStrength).toFixed(3));
  rootStyle?.setProperty?.("--ui-tint-opacity", (.12 * effectStrength).toFixed(3));
  // A nearly clear fill still needs refraction to read as glass rather than a
  // transparent sheet. Keep the blur meaningful across the whole slider.
  rootStyle?.setProperty?.("--ui-header-blur", "8.0px");
  rootStyle?.setProperty?.("--ui-panel-blur", "8.0px");
  if (persist) {
    try {
      window.localStorage?.setItem(UI_OPACITY_STORAGE_KEY, String(percent));
      window.localStorage?.setItem(UI_OPACITY_STORAGE_VERSION_KEY, UI_OPACITY_STORAGE_VERSION);
    } catch {}
  }
  return percent;
}

function migrateUiTransparencyToOpacity(value, version) {
  if (value == null || String(value).trim() === "") return null;
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) return null;
  let transparency = Math.max(0, Math.min(90, Math.round(parsed)));
  const savedVersion = String(version ?? "").trim();
  if (!savedVersion && transparency === UI_TRANSPARENCY_LEGACY_MAX) transparency = 90;
  // The reported v2 preference is already displayed as 0; keep that visible
  // setting while correcting what the endpoint means in the new opacity UI.
  if (savedVersion === UI_TRANSPARENCY_STORAGE_VERSION && transparency === 0) return 0;
  return normalizeUiOpacity(100 - transparency);
}

function restoreUiOpacity() {
  let saved = UI_OPACITY_DEFAULT;
  try {
    const storage = window.localStorage;
    const storedOpacity = storage?.getItem(UI_OPACITY_STORAGE_KEY);
    if (storedOpacity != null && String(storedOpacity).trim() !== "" && Number.isFinite(Number(storedOpacity))) {
      saved = normalizeUiOpacity(storedOpacity);
      if (storage?.getItem(UI_OPACITY_STORAGE_VERSION_KEY) !== UI_OPACITY_STORAGE_VERSION) {
        storage?.setItem(UI_OPACITY_STORAGE_KEY, String(saved));
        storage?.setItem(UI_OPACITY_STORAGE_VERSION_KEY, UI_OPACITY_STORAGE_VERSION);
      }
    } else {
      const migrated = migrateUiTransparencyToOpacity(
        storage?.getItem(UI_TRANSPARENCY_STORAGE_KEY),
        storage?.getItem(UI_TRANSPARENCY_STORAGE_VERSION_KEY),
      );
      saved = migrated ?? UI_OPACITY_DEFAULT;
      storage?.setItem(UI_OPACITY_STORAGE_KEY, String(saved));
      storage?.setItem(UI_OPACITY_STORAGE_VERSION_KEY, UI_OPACITY_STORAGE_VERSION);
    }
  } catch {}
  return applyUiOpacity(saved, false);
}

// Fade only the free space between the last result and the opacity control.
function bindMapDockFade() {
  const panel = document.getElementById("mapTools");
  const footer = panel?.querySelector(".ui-opacity-control");
  const resultList = document.getElementById("mapResults");
  const controls = panel?.querySelector(".map-tool-footer");
  if (!footer || !resultList || !controls || typeof ResizeObserver === "undefined") return;
  const update = () => {
    const top = panel.getBoundingClientRect().top;
    const start = Math.max(resultList.getBoundingClientRect().bottom, controls.getBoundingClientRect().bottom) - top;
    const end = footer.getBoundingClientRect().top - top;
    const gap = end - start;
    if (gap > 70) {
      const transition = Math.min(84, gap * .46);
      panel.style.setProperty("--dock-mask", `linear-gradient(to bottom, black ${start}px, transparent ${start + transition}px, transparent ${end - transition}px, black ${end}px)`);
    } else {
      panel.style.removeProperty("--dock-mask");
    }
  };
  const observer = new ResizeObserver(update);
  [panel, footer, controls, resultList].forEach(element => observer.observe(element));
}

function bindUiOpacity() {
  bindMapDockFade();
  if (!els.uiOpacity) return;
  els.uiOpacity.addEventListener("input", event => applyUiOpacity(event.target.value, false));
  els.uiOpacity.addEventListener("change", event => applyUiOpacity(event.target.value, true));
}

async function request(url, options = {}) {
  if (!API_TOKEN) throw new Error("The secure local fishing session is unavailable. Reopen the Fish tab.");
  const headers = new Headers(options.headers || {});
  headers.set(API_TOKEN_HEADER, API_TOKEN);
  const response = await fetch(url, { ...options, headers });
  if (response.status === 204) return null;
  const contentType = response.headers.get("content-type") || "";
  const payload = contentType.includes("application/json") ? await response.json() : await response.text();
  if (!response.ok) {
    const message = payload?.message || payload?.error || (typeof payload === "string" ? payload : `Request failed (${response.status})`);
    throw new Error(message);
  }
  return payload;
}

function showToast(message, error = false) {
  window.clearTimeout(toastTimer);
  els.toast.textContent = message;
  els.toast.classList.toggle("is-error", error);
  els.toast.classList.add("is-visible");
  toastTimer = window.setTimeout(() => els.toast.classList.remove("is-visible"), 3200);
}

function escapeHtml(value) {
  return String(value ?? "").replace(/[&<>'"]/g, char => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", "'": "&#39;", '"': "&quot;" })[char]);
}

const numberFormats = new Map();
function number(value, maximumFractionDigits = 0) {
  const n = Number(value);
  if (!Number.isFinite(n)) return "—";
  let formatter = numberFormats.get(maximumFractionDigits);
  if (!formatter) {
    formatter = new Intl.NumberFormat("de-DE", { maximumFractionDigits });
    numberFormats.set(maximumFractionDigits, formatter);
  }
  return formatter.format(n);
}


// Editable whole counts share the app's dotted grouping. Machine data stays numeric.
function wholeAmount(text) {
  const value = String(text ?? "").trim().replace(/\s+/g, "");
  if (!/^(?:\d+|[1-9]\d{0,2}(?:\.\d{3})+)$/.test(value)) return NaN;
  const n = Number(value.replace(/\./g, ""));
  return Number.isSafeInteger(n) ? n : NaN;
}

// Keep the edit as text; grouping must not round silver or change invalid input.
function groupWholeEdit(text, start, end, previous = null, inputType = "") {
  const unchanged = () => ({ text, start, end });
  if (!text) return unchanged();
  const valid = value => /^(?:\d+|[1-9]\d{0,2}(?:\.\d{3})+)$/.test(value);
  let local = false;
  if (previous && valid(previous.text)) {
    const { text: old, start: a, end: b } = previous;
    const prefix = old.slice(0, a), suffix = old.slice(b);
    const insertedLength = text.length - prefix.length - suffix.length;
    local = insertedLength >= 0 && text.startsWith(prefix) && text.endsWith(suffix)
      && /^\d*$/.test(text.slice(prefix.length, prefix.length + insertedLength));
    if (a === b && inputType === "deleteContentBackward" && a > 0
        && old.slice(0, a - 1) + old.slice(a) === text) {
      local = true;
      if (old[a - 1] === "." && a >= 2) {
        text = old.slice(0, a - 2) + old.slice(a); start = end = a - 2;
      }
    } else if (a === b && inputType === "deleteContentForward"
        && old.slice(0, a) + old.slice(a + 1) === text) {
      local = true;
      if (old[a] === "." && a + 1 < old.length) {
        text = old.slice(0, a) + old.slice(a + 2); start = end = a;
      }
    }
  }
  if (!local && !valid(text)) return unchanged();
  const digits = text.replace(/\./g, "");
  if (!/^\d*$/.test(digits)) return unchanged();
  const significant = digits.replace(/^0+(?=\d)/, "");
  const formatted = significant.replace(/\B(?=(\d{3})+(?!\d))/g, ".");
  const removedZeros = digits.length - significant.length;
  const offset = raw => {
    const safe = Math.max(0, Math.min(raw ?? text.length, text.length));
    const wanted = Math.max(0, text.slice(0, safe).replace(/\D/g, "").length - removedZeros);
    if (!wanted) return 0;
    let count = 0;
    for (let i = 0; i < formatted.length; i++) {
      if (/\d/.test(formatted[i])) count++;
      if (count === wanted) return text[safe - 1] === "." && formatted[i + 1] === "." ? i + 2 : i + 1;
    }
    return formatted.length;
  };
  return { text: formatted, start: offset(start), end: offset(end) };
}

const groupedAmountInputs = new WeakSet();
function bindGroupedAmountInputs() {
  // Other numeric controls are bounded below 1,000 (levels, time and percent).
  for (const id of ["haulMastery", "profileMastery", "haulSoldAmount", "saleFinalAmount"]) {
    const input = els[id];
    if (!input || groupedAmountInputs.has(input)) continue;
    groupedAmountInputs.add(input);
    let previous = null;
    input.addEventListener("beforeinput", event => {
      previous = { text: input.value, start: input.selectionStart, end: input.selectionEnd, inputType: event.inputType };
    });
    input.addEventListener("input", event => {
      if (event.isComposing) return;
      const result = groupWholeEdit(input.value, input.selectionStart, input.selectionEnd, previous, event.inputType || previous?.inputType);
      const direction = input.selectionDirection;
      if (result.text !== input.value) {
        input.value = result.text;
        input.setSelectionRange(result.start, result.end, direction);
      }
      previous = null;
    }, true);
  }
}

const LIFE_SKILL_RANK_OFFSETS = Object.freeze({ Beginner: 0, Apprentice: 10, Skilled: 20, Professional: 30, Artisan: 40, Master: 50, Guru: 80 });

function autoFishingDelaySeconds(reductionPercent) {
  const reduction = Math.max(0, Math.min(66.67, Number(reductionPercent) || 0));
  return Math.max(60, Math.round(180 * (1 - reduction / 100) * 10) / 10);
}

function lifeSkillAbsoluteLevel(rank, level) {
  if (!Object.hasOwn(LIFE_SKILL_RANK_OFFSETS, String(rank))
      || level == null || typeof level === "boolean" || String(level).trim() === "") return null;
  const offset = LIFE_SKILL_RANK_OFFSETS[String(rank)];
  const value = Number(level);
  const maximum = rank === "Guru" ? 100 : rank === "Master" ? 30 : 10;
  return !Number.isInteger(value) || value < 1 || value > maximum ? null : offset + value;
}

function bargainBonusFromTradingLevel(rank, level) {
  const absolute = lifeSkillAbsoluteLevel(rank, level);
  return absolute == null ? 0 : Math.round((5 + absolute * .5) * 10) / 10;
}

function resourceLabel(value) {
  return ({ abundant: "Abundant", average: "Average", "not-enough": "Not Enough", exhausted: "Exhausted" })[String(value || "")] || "Not recorded";
}

function silver(value) {
  const n = Number(value);
  if (!Number.isFinite(n)) return "Unknown";
  if (Math.abs(n) >= 1e9) return `${(n / 1e9).toFixed(n >= 1e10 ? 1 : 2).replace(".", ",")}B`;
  if (Math.abs(n) >= 1e6) return `${(n / 1e6).toFixed(n >= 1e8 ? 0 : 1).replace(".", ",")}M`;
  if (Math.abs(n) >= 1e3) return `${(n / 1e3).toFixed(n >= 1e5 ? 0 : 1).replace(".", ",")}K`;
  return number(n);
}

function finiteNumberOrNull(value) {
  if (value == null || value === "") return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function setupToolMeta(equipment, method = "rod") {
  return TOOL_ITEMS[equipment] || {
    icon: method === "harpoon" ? 16154 : 16141,
    shortLabel: method === "harpoon" ? "Harpoon" : "Fishing",
    gradeClass: "grade-general",
  };
}

function updateCaptureSetupPreview() {
  const method = state.method.capture;
  const setup = state.fishingSetups.find(item => item.id === state.captureSetupId);
  const equipment = setup?.equipment || state.captureEquipment[method];
  const meta = setupToolMeta(equipment, method);
  els.haulSetupPreview.className = `setup-tool-preview grade-frame ${meta.gradeClass}`;
  const image = $("img", els.haulSetupPreview);
  image.src = `/icon/${meta.icon}.webp`;
  els.haulSetupPreview.ariaDescription = equipment || meta.shortLabel;
}

function captureSetupLabel(setup) {
  const details = [`${number(setup.mastery)} mastery`];
  if (setup.method === "rod") {
    if (setup.fishingSpeed != null && setup.fishingSpeed !== "") details.push(`Fishing ${setup.fishingSpeed}/5`);
    if (setup.autoFishingDelaySeconds) details.push(`${setup.autoFishingDelaySeconds}s`);
  }
  return `${setup.name} \u00b7 ${details.join(" \u00b7 ")}`;
}

function renderCaptureSetupOptions() {
  const method = state.method.capture;
  const setups = state.fishingSetups.filter(setup => setup.method === method);
  if (!setups.some(setup => setup.id === state.captureSetupId)) state.captureSetupId = "";
  els.haulSetupSelect.innerHTML = `<option value="">Custom settings</option>${setups.map(setup => `<option value="${escapeHtml(setup.id)}">${escapeHtml(captureSetupLabel(setup))}</option>`).join("")}`;
  els.haulSetupSelect.value = state.captureSetupId;
  els.haulSetupDelete.classList.toggle("is-hidden", !state.captureSetupId);
  els.haulSetupSelect.closest(".saved-setup-control").classList.toggle("has-delete", Boolean(state.captureSetupId));
  updateCaptureSetupPreview();
}

function refreshSetupOptions() {
  const method = state.method.stats;
  const available = new Map();
  state.fishingSetups.filter(setup => setup.method === method).forEach(setup => available.set(setup.id, setup));
  state.sessions.filter(session => session.method === method).forEach(session => {
    const id = String(session.setupId || session.setup_id || "").trim();
    if (!id || available.has(id)) return;
    available.set(id, {
      id,
      name: session.setupName || session.setup_name || "Saved setup",
      method,
      equipment: session.equipment || "",
      mastery: session.mastery,
      fishingSpeed: session.fishingSpeed ?? session.fishing_speed,
      autoFishingDelaySeconds: session.autoFishingDelaySeconds ?? session.auto_fishing_delay_seconds,
    });
  });
  const current = available.has(els.statsSetup.value) ? els.statsSetup.value : "all";
  const options = [...available.values()].sort((a,b) => String(a.name).localeCompare(String(b.name)));
  els.statsSetup.innerHTML = `<option value="all">All setups</option>${options.map(setup => `<option value="${escapeHtml(setup.id)}">${escapeHtml(captureSetupLabel(setup))}</option>`).join("")}`;
  els.statsSetup.value = current;
}

async function loadFishingSetups() {
  const result = await request("/api/fishing-setups");
  state.fishingSetups = Array.isArray(result) ? result : Array.isArray(result?.setups) ? result.setups : [];
  renderCaptureSetupOptions();
  refreshSetupOptions();
  return state.fishingSetups;
}

function markCaptureSetupCustom() {
  if (state.captureSetupId) {
    state.captureSetupId = "";
    renderCaptureSetupOptions();
  } else {
    updateCaptureSetupPreview();
  }
}

function captureKeepFrom(session) {
  const value = session.keepFrom ?? session.keep_from;
  return ["all","green","blue","yellow","red"].includes(value) ? value : "unknown";
}

function keepFromLabel(keep) {
  return ({all:"Keep all fish",green:"Green and up",blue:"Blue and up",yellow:"Yellow and up",red:"Red only"})[keep] || "Discard not recorded";
}

function syncDiscardControls() {
  if (!els.haulKeep) return;
  for (const button of $$("[data-discard-keep]")) button.setAttribute("aria-pressed",String(button.dataset.discardKeep === els.haulKeep.value));
  const summary = document.querySelector(".haul-discard-summary");
  if (summary) summary.textContent = keepFromLabel(els.haulKeep.value);
}

function bindDiscardControls() {
  const buttons = $$("[data-discard-keep]");
  const choose = button => {
    els.haulKeep.value = button.dataset.discardKeep;
    els.haulKeep.dispatchEvent(new Event("change",{bubbles:true}));
  };
  for (const button of buttons) {
    button.addEventListener("click",()=>choose(button));
    button.addEventListener("keydown",event=>{
      if (!["ArrowLeft","ArrowRight","Home","End"].includes(event.key)) return;
      event.preventDefault();
      const index = event.key === "Home" ? 0 : event.key === "End" ? buttons.length-1
        : (buttons.indexOf(button)+(event.key === "ArrowRight" ? 1 : -1)+buttons.length)%buttons.length;
      choose(buttons[index]);buttons[index].focus();
    });
  }
  els.haulKeep.addEventListener("change",syncDiscardControls);
  syncDiscardControls();
}

function updateFishingMetrics() {
  syncDiscardControls();
  const rod = state.method.capture === "rod";
  const afk = els.haulStyle.value === "afk";
  els.fishingMetrics.classList.toggle("is-hidden", !rod);
  els.fishingMetrics.classList.toggle("single", rod && !afk);
  els.haulAutoDelayField.classList.toggle("is-hidden", !afk);
  const reduction = Math.max(0, Math.min(66.67, Number(state.captureAutoFishingReductionPercent) || 0));
  const delay = autoFishingDelaySeconds(reduction);
  els.haulAutoDelay.textContent = `${number(delay, 1)} sec`;
  els.haulAutoReductionLabel.textContent = `${number(reduction, 1)}% reduction · after bite`;
}

function applyCaptureSetup(id) {
  const setup = state.fishingSetups.find(item => item.id === id && item.method === state.method.capture);
  state.captureSetupId = setup?.id || "";
  if (!setup) {
    renderCaptureSetupOptions();
    return;
  }
  state.captureEquipment[setup.method] = setup.equipment;
  const gear = $(`.gear-option[data-equipment="${CSS.escape(setup.equipment)}"]`, setup.method === "rod" ? els.rodGear : els.harpoonGear);
  if (gear) {
    $$(".gear-option", gear.closest(".gear-options")).forEach(button => {
      const active = button === gear;
      button.classList.toggle("is-active", active);
      button.setAttribute("aria-pressed", String(active));
    });
  }
  els.haulMastery.value = number(setup.mastery);
  if (setup.method === "rod") {
    els.haulFishingSpeed.value = setup.fishingSpeed ?? "";
    els.haulAutoDelay.value = setup.autoFishingDelaySeconds ?? "";
  }
  renderCaptureSetupOptions();
  updateFishingMetrics();
}

function openCaptureSetupEditor() {
  const method = state.method.capture;
  const equipment = state.captureEquipment[method];
  const meta = setupToolMeta(equipment, method);
  const existing = state.fishingSetups.find(setup => setup.id === state.captureSetupId);
  els.haulSetupName.value = existing ? `${existing.name} copy` : `${meta.shortLabel} ${method === "rod" ? "Fishing" : "Harpoon"}`;
  els.haulSetupEditor.classList.remove("is-hidden");
  els.haulSetupName.focus();
  els.haulSetupName.select();
}

function closeCaptureSetupEditor() {
  els.haulSetupEditor.classList.add("is-hidden");
  els.haulSetupName.value = "";
}

function currentCaptureSetupValues() {
  const method = state.method.capture;
  const mastery = wholeAmount(els.haulMastery.value);
  if (!Number.isFinite(mastery) || mastery < 0 || mastery > Number(els.haulMastery.max || 3000)) throw new Error("Enter the exact fishing mastery for this setup.");
  let fishingSpeed = null;
  let autoFishingDelaySeconds = null;
  if (method === "rod") {
    fishingSpeed = Number(els.haulFishingSpeed.value);
    if (!Number.isInteger(fishingSpeed) || fishingSpeed < 0 || fishingSpeed > 5) throw new Error("Choose the Fishing Speed level used with this setup.");
    if (els.haulAutoDelay.value !== "") {
      autoFishingDelaySeconds = Number(els.haulAutoDelay.value);
      if (!Number.isInteger(autoFishingDelaySeconds) || autoFishingDelaySeconds < 60 || autoFishingDelaySeconds > 180) throw new Error("Auto-fishing must be between 60 and 180 seconds.");
    }
    if (els.haulStyle.value === "afk" && autoFishingDelaySeconds == null) throw new Error("Enter the effective AFK timer, or choose Max for 60 seconds.");
  }
  return {
    method,
    equipment: state.captureEquipment[method],
    mastery,
    fishingSpeed,
    autoFishingDelaySeconds,
  };
}

function newSetupId() {
  if (globalThis.crypto?.randomUUID) return globalThis.crypto.randomUUID();
  return `setup-${Date.now()}-${Math.random().toString(16).slice(2)}`;
}

async function saveCaptureSetup() {
  const name = els.haulSetupName.value.trim();
  if (!name) { showToast("Give this setup a short name.", true); els.haulSetupName.focus(); return; }
  let values;
  try { values = currentCaptureSetupValues(); }
  catch (error) { showToast(error.message, true); return; }
  if (state.fishingSetups.some(setup => setup.method === values.method && setup.name.toLowerCase() === name.toLowerCase())) {
    showToast("A setup with that name already exists.", true);
    els.haulSetupName.focus();
    return;
  }
  const setup = { id: newSetupId(), name, ...values };
  const original = els.haulSetupConfirm.textContent;
  els.haulSetupConfirm.disabled = true;
  els.haulSetupConfirm.textContent = "Saving";
  try {
    const result = await request("/api/fishing-setups", {
      method: "PUT",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ setups: [...state.fishingSetups, setup] }),
    });
    state.fishingSetups = result.setups || [];
    state.captureSetupId = setup.id;
    closeCaptureSetupEditor();
    renderCaptureSetupOptions();
    refreshSetupOptions();
    showToast("Fishing setup saved.");
  } catch (error) {
    showToast(error.message, true);
  } finally {
    els.haulSetupConfirm.disabled = false;
    els.haulSetupConfirm.textContent = original;
  }
}

async function deleteCaptureSetup() {
  const setup = state.fishingSetups.find(item => item.id === state.captureSetupId);
  if (!setup || !window.confirm(`Delete the saved setup \"${setup.name}\"? Existing hauls keep their saved setup details.`)) return;
  try {
    const result = await request("/api/fishing-setups", {
      method: "PUT",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ setups: state.fishingSetups.filter(item => item.id !== setup.id) }),
    });
    state.fishingSetups = result.setups || [];
    state.captureSetupId = "";
    renderCaptureSetupOptions();
    refreshSetupOptions();
    showToast("Fishing setup deleted.");
  } catch (error) {
    showToast(error.message, true);
  }
}

function activeProfile() {
  return state.fishingProfiles.find(profile => profile.id === state.activeProfileId) || null;
}

function profileDisplayLabels(profiles) {
  const counts = new Map();
  profiles.forEach(profile => {
    const key = String(profile.name ?? "").toLocaleLowerCase();
    counts.set(key, (counts.get(key) || 0) + 1);
  });
  const occurrences = new Map();
  return new Map(profiles.map(profile => {
    const name = String(profile.name ?? "");
    const key = name.toLocaleLowerCase();
    const count = counts.get(key) || 1;
    const occurrence = (occurrences.get(key) || 0) + 1;
    occurrences.set(key, occurrence);
    const method = profile.method === "harpoon" ? "Harpooning" : "Fishing";
    const label = count > 1
      ? `${name} · ${method} · ${number(profile.mastery)} mastery · ${occurrence}/${count}`
      : name;
    return [profile.id, label];
  }));
}

function profileLabel(profile) {
  const details = [`${number(profile.mastery)} mastery`];
  if (profile.fishingRank && profile.fishingLevel) details.push(`${profile.fishingRank} ${profile.fishingLevel}`);
  if (profile.method === "rod" && profile.autoFishingReductionPercent != null) details.push(`${number(autoFishingDelaySeconds(profile.autoFishingReductionPercent), 1)}s auto`);
  return `${profile.name} · ${details.join(" · ")}`;
}

function updateProfileButton() {
  const profile = activeProfile();
  const method = profile?.method || "rod";
  const equipment = profile ? profile.equipment : "Balenos Rod";
  const meta = setupToolMeta(equipment, method);
  const displayName = profile
    ? profileDisplayLabels(state.fishingProfiles).get(profile.id) || profile.name
    : "Create profile";
  els.profileButtonName.textContent = displayName;
  els.profileButton.setAttribute("aria-label", profile ? `Fishing profile: ${profile.name}` : "Create a fishing profile");
  els.profileButtonTool.className = `profile-button-tool grade-frame ${meta.gradeClass}`;
  $("img", els.profileButtonTool).src = `/icon/${meta.icon}.webp`;
  els.profileButton.removeAttribute("title");
}

function updateCaptureProfilePreview() {
  const method = state.method.capture;
  const profile = state.fishingProfiles.find(item => item.id === state.captureProfileId);
  const equipment = profile ? profile.equipment : state.captureEquipment[method];
  const meta = setupToolMeta(equipment, method);
  els.haulProfilePreview.className = `setup-tool-preview grade-frame ${meta.gradeClass}`;
  const image = $("img", els.haulProfilePreview);
  image.src = `/icon/${meta.icon}.webp`;
  els.haulProfilePreview.ariaDescription = equipment || meta.shortLabel;
}

function renderCaptureProfileOptions() {
  const method = state.method.capture;
  const profiles = state.fishingProfiles.filter(profile => profile.method === method);
  const labels = profileDisplayLabels(profiles);
  if (!profiles.some(profile => profile.id === state.captureProfileId)) state.captureProfileId = "";
  els.haulProfileSelect.innerHTML = `<option value="">Custom settings</option>${profiles.map(profile => `<option value="${escapeHtml(profile.id)}">${escapeHtml(labels.get(profile.id) || profile.name)}</option>`).join("")}`;
  els.haulProfileSelect.value = state.captureProfileId;
  updateCaptureProfilePreview();
}

function refreshProfileOptions() {
  const method = state.method.stats;
  const available = new Map();
  state.fishingProfiles.filter(profile => profile.method === method).forEach(profile => available.set(profile.id, profile));
  state.sessions.filter(session => session.method === method).forEach(session => {
    const rawId = session.profileId ?? session.profile_id ?? session.setupId ?? session.setup_id;
    const id = rawId == null ? "" : String(rawId);
    if (!id.trim() || available.has(id)) return;
    available.set(id, {
      id,
      name: session.profileName || session.profile_name || session.setupName || session.setup_name || "Saved profile",
      method,
      equipment: session.equipment || "",
      mastery: session.mastery,
      fishingRank: session.fishingRank,
      fishingLevel: session.fishingLevel,
      autoFishingReductionPercent: session.autoFishingReductionPercent ?? session.auto_fishing_reduction_percent ?? (session.autoFishingDelaySeconds ? (1 - Number(session.autoFishingDelaySeconds) / 180) * 100 : 0),
      autoFishingDelaySeconds: session.autoFishingDelaySeconds ?? session.auto_fishing_delay_seconds,
    });
  });
  const current = available.has(els.statsProfile.value) ? els.statsProfile.value : "all";
  const options = [...available.values()].sort((a,b) => String(a.name).localeCompare(String(b.name)));
  const labels = profileDisplayLabels(options);
  els.statsProfile.innerHTML = `<option value="all">All profiles</option>${options.map(profile => `<option value="${escapeHtml(profile.id)}">${escapeHtml(labels.get(profile.id) || profile.name || "Saved profile")}</option>`).join("")}`;
  els.statsProfile.value = current;
}

function renderProfileViews() {
  updateProfileButton();
  renderCaptureProfileOptions();
  refreshProfileOptions();
  if (!els.profileModal.classList.contains("is-hidden")) renderProfileList();
}

async function loadFishingProfiles({ preserveHaul = false } = {}) {
  const result = await request("/api/profiles");
  state.fishingProfiles = Array.isArray(result?.profiles) ? result.profiles : [];
  state.activeProfileId = String(result?.activeProfileId || "");
  if (preserveHaul) {
    // Statistics only needs the reference profiles. Applying one here would
    // replace a custom rod, mastery or detached historical edit in Add haul.
    updateProfileButton();
    return state.fishingProfiles;
  }
  const profile = activeProfile();
  state.captureProfileId = profile?.id || "";
  if (profile) applyProfileToCapture(profile, false);
  renderProfileViews();
  return state.fishingProfiles;
}

function legacyMigrationCount(value) {
  const parsed = Number(value);
  return Number.isSafeInteger(parsed) && parsed >= 0 ? parsed : 0;
}

function renderProfileMigrationNotice() {
  if (!els.profileMigrationNotice) return;
  const migration = state.legacyMigration;
  const loadoutCount = legacyMigrationCount(migration?.loadoutCount);
  if (!migration || loadoutCount === 0) {
    els.profileMigrationNotice.classList.add("is-hidden");
    return;
  }

  const importedCount = Math.min(loadoutCount, legacyMigrationCount(migration.importedProfileCount));
  const preservedDeletedCount = Math.min(loadoutCount, legacyMigrationCount(migration.preservedDeletedProfileCount));
  const archiveOnlyCount = Math.min(loadoutCount, legacyMigrationCount(migration.archiveOnlyLoadoutCount));
  const backupPath = String(migration.backupRelativePath || "").trim();
  els.profileMigrationTitle.textContent = archiveOnlyCount
    ? "Profile migration needs repair"
    : preservedDeletedCount
      ? "v0.1.7 profiles updated"
      : "v0.1.7 profiles imported";
  els.profileMigrationSummary.textContent = archiveOnlyCount
    ? `${number(archiveOnlyCount)} ${archiveOnlyCount === 1 ? "profile is" : "profiles are"} missing from an earlier preview migration. Restore the exact backup as fishing/fishing-journal.json in this personal data folder, then restart to load every profile.`
    : preservedDeletedCount
      ? `${number(importedCount)} source ${importedCount === 1 ? "profile is" : "profiles are"} available. ${number(preservedDeletedCount)} ${preservedDeletedCount === 1 ? "profile you previously deleted stays" : "profiles you previously deleted stay"} deleted. The exact v0.1.7 source remains in your local backup.`
      : `All ${number(importedCount)} ${importedCount === 1 ? "profile was" : "profiles were"} imported. The exact v0.1.7 source remains in your local backup.`;
  els.profileMigrationPath.textContent = backupPath
    ? `Personal data folder › ${backupPath}`
    : "Exact backup retained in your personal data folder";
  els.profileMigrationCopy.classList.toggle("is-hidden", !backupPath);
  els.profileMigrationNotice.classList.remove("is-hidden");
}

async function loadLegacyMigrationStatus() {
  const result = await request("/api/migration-status");
  state.legacyMigration = result?.legacyV017 && typeof result.legacyV017 === "object"
    ? result.legacyV017
    : null;
  renderProfileMigrationNotice();
  return state.legacyMigration;
}

async function copyLegacyMigrationBackupPath() {
  const backupPath = String(state.legacyMigration?.backupRelativePath || "").trim();
  if (!backupPath) return;
  try {
    if (typeof navigator.clipboard?.writeText === "function") {
      await navigator.clipboard.writeText(backupPath);
    } else {
      const field = document.createElement("textarea");
      field.value = backupPath;
      field.setAttribute("readonly", "");
      field.style.position = "fixed";
      field.style.opacity = "0";
      document.body.appendChild(field);
      field.select();
      const copied = document.execCommand?.("copy");
      field.remove();
      if (!copied) throw new Error("Copy is unavailable");
    }
    showToast("Exact local backup path copied.");
  } catch {
    showToast("Could not copy the backup path. It remains shown in the profile notice.", true);
  }
}

async function persistFishingProfiles(profiles, activeProfileId) {
  const result = await request("/api/profiles", {
    method: "PUT",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ profiles, activeProfileId: activeProfileId || null }),
  });
  state.fishingProfiles = Array.isArray(result?.profiles) ? result.profiles : [];
  state.activeProfileId = String(result?.activeProfileId || "");
  renderProfileViews();
  return result;
}

function markCaptureProfileCustom() {
  if (state.editingSessionId) state.editingProfileDetached = true;
  if (state.captureProfileId) {
    state.captureProfileId = "";
    renderCaptureProfileOptions();
  } else {
    updateCaptureProfilePreview();
  }
}

function syncCaptureMethod(method) {
  state.method.capture = method;
  $$('[data-method-switch="capture"] [data-method]').forEach(button => button.classList.toggle("is-active", button.dataset.method === method));
  els.rodGear.classList.toggle("is-hidden", method !== "rod");
  els.harpoonGear.classList.toggle("is-hidden", method !== "harpoon");
}

function applyProfileToCapture(profile, render = true) {
  if (!profile) {
    state.captureProfileId = "";
    if (render) renderCaptureProfileOptions();
    return;
  }
  syncCaptureMethod(profile.method);
  state.captureProfileId = profile.id;
  state.captureEquipment[profile.method] = profile.equipment;
  const gearContainer = profile.method === "rod" ? els.rodGear : els.harpoonGear;
  const gear = $(`.gear-option[data-equipment="${CSS.escape(profile.equipment)}"]`, profile.method === "rod" ? els.rodGear : els.harpoonGear);
  $$(".gear-option", gearContainer).forEach(button => {
    const active = button === gear;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
  els.haulMastery.value = number(profile.mastery);
  if (profile.method === "rod") {
    state.captureAutoFishingReductionPercent = Number(profile.autoFishingReductionPercent) || 0;
  }
  if (render) renderCaptureProfileOptions();
  updateFishingMetrics();
}

async function selectCaptureProfile(id) {
  const profile = state.fishingProfiles.find(item => item.id === id) || null;
  if (!profile) {
    if (state.editingSessionId) state.editingProfileDetached = true;
    state.captureProfileId = "";
    renderCaptureProfileOptions();
    return;
  }
  const previousActive = state.activeProfileId;
  state.editingProfileDetached = false;
  applyProfileToCapture(profile);
  state.activeProfileId = profile.id;
  updateProfileButton();
  try {
    await persistFishingProfiles(state.fishingProfiles, profile.id);
  } catch (error) {
    state.activeProfileId = previousActive;
    updateProfileButton();
    showToast(error.message, true);
  }
}

function newProfileId() {
  if (globalThis.crypto?.randomUUID) return globalThis.crypto.randomUUID();
  return `profile-${Date.now()}-${Math.random().toString(16).slice(2)}`;
}

function defaultProfile(method = "rod") {
  return {
    id: "",
    name: "",
    method,
    equipment: method === "harpoon" ? "Thin Harpoon" : "Balenos Rod",
    mastery: 0,
    fishingRank: "Beginner",
    fishingLevel: 1,
    autoFishingReductionPercent: method === "rod" ? 0 : null,
    tradingRank: "Beginner",
    tradingLevel: 1,
    notes: "",
    createdAtUtc: null,
    updatedAtUtc: null,
  };
}

function updateProfileDerivedValues() {
  [[els.profileFishingRank, els.profileFishingLevel], [els.profileTradingRank, els.profileTradingLevel]].forEach(([rank, level]) => {
    const selected = Boolean(rank.value);
    level.disabled = !selected;
    level.required = selected;
    if (!selected) {
      level.value = "";
      return;
    }
    const maximum = rank.value === "Guru" ? 100 : rank.value === "Master" ? 30 : 10;
    level.max = String(maximum);
    if (Number(level.value) > maximum) level.value = String(maximum);
  });
  const reductionSet = els.profileAutoReductionPercent.value !== "";
  const reduction = reductionSet
    ? Math.max(0, Math.min(66.67, Number(els.profileAutoReductionPercent.value) || 0))
    : null;
  const autoLabel = reductionSet
    ? `${number(autoFishingDelaySeconds(reduction), 1)} sec after bite`
    : "Not set · 180 sec neutral";
  els.profileAutoDelay.value = autoLabel;
  els.profileAutoDelay.textContent = autoLabel;
  const bargain = bargainBonusFromTradingLevel(els.profileTradingRank.value, els.profileTradingLevel.value);
  els.profileBargainPreview.textContent = `${number(bargain, 1)}%`;
}

function renderProfileEquipmentOptions() {
  const method = els.profileMethod.value;
  const values = method === "rod" ? ["Balenos Rod", "Triple-Float Rod"] : ["Thin Harpoon", "Thick Harpoon", "Manos Harpoon"];
  els.profileEquipmentOptions.innerHTML = values.map(value => {
    const meta = setupToolMeta(value, method);
    const active = els.profileEquipment.value === value;
    return `<button type="button" class="profile-equipment-option ${active ? "is-active" : ""}" data-profile-equipment="${escapeHtml(value)}" aria-pressed="${active}"><span class="grade-frame ${meta.gradeClass}"><img src="/icon/${meta.icon}.webp" alt=""></span><strong>${escapeHtml(meta.shortLabel)}</strong></button>`;
  }).join("");
  $$('[data-profile-equipment]', els.profileEquipmentOptions).forEach(button => button.addEventListener("click", () => {
    els.profileEquipment.value = button.dataset.profileEquipment;
    els.profileEquipmentText.value = button.dataset.profileEquipment;
    renderProfileEquipmentOptions();
  }));
}

function setProfileMethod(method) {
  els.profileMethod.value = method;
  $$('[data-profile-method]').forEach(button => {
    const active = button.dataset.profileMethod === method;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
  const rod = method === "rod";
  els.profileAutoDelayField.classList.toggle("is-hidden", !rod);
  renderProfileEquipmentOptions();
  updateProfileDerivedValues();
}

function renderProfileList() {
  if (!state.fishingProfiles.length) {
    els.profileList.innerHTML = `<div class="profile-list-empty"><strong>No profiles yet</strong><span>Create one profile for quick haul entry.</span></div>`;
    return;
  }
  const labels = profileDisplayLabels(state.fishingProfiles);
  els.profileList.innerHTML = state.fishingProfiles.map(profile => {
    const meta = setupToolMeta(profile.equipment, profile.method);
    const active = profile.id === state.activeProfileId;
    const selected = profile.id === state.profileEditingId;
    return `<button type="button" class="profile-list-item ${active ? "is-active" : ""} ${selected ? "is-selected" : ""}" data-profile-edit="${escapeHtml(profile.id)}"><span class="profile-list-icon grade-frame ${meta.gradeClass}"><img src="/icon/${meta.icon}.webp" alt=""></span><span><strong>${escapeHtml(labels.get(profile.id) || profile.name)}</strong><small>${number(profile.mastery)} mastery${profile.method === "rod" && profile.autoFishingDelaySeconds ? ` · ${profile.autoFishingDelaySeconds}s` : ""}</small></span>${active ? `<em>Active</em>` : ""}</button>`;
  }).join("");
  $$('[data-profile-edit]', els.profileList).forEach(button => button.addEventListener("click", () => editProfile(button.dataset.profileEdit)));
}

function editProfile(id, rerenderList = true) {
  const profile = state.fishingProfiles.find(item => item.id === id) || defaultProfile(state.method.capture);
  state.profileEditingId = profile.id || "";
  els.profileName.value = profile.name ?? "";
  els.profileEquipment.value = profile.equipment ?? "";
  els.profileEquipmentText.value = profile.equipment ?? "";
  els.profileMastery.value = number(profile.mastery ?? 0);
  els.profileFishingRank.value = profile.fishingRank || "";
  els.profileFishingLevel.value = profile.fishingLevel == null ? "" : String(profile.fishingLevel);
  els.profileAutoReductionPercent.value = profile.autoFishingReductionPercent == null ? "" : String(profile.autoFishingReductionPercent);
  els.profileTradingRank.value = profile.tradingRank || "";
  els.profileTradingLevel.value = profile.tradingLevel == null ? "" : String(profile.tradingLevel);
  els.profileNotes.value = profile.notes ?? "";
  state.profileEditorBaseline = profile.id ? {
    id: profile.id,
    name: els.profileName.value,
    equipment: els.profileEquipmentText.value,
    notes: els.profileNotes.value,
  } : null;
  els.profileDelete.classList.toggle("is-hidden", !profile.id);
  els.profileActiveBadge.classList.toggle("is-hidden", !profile.id || profile.id !== state.activeProfileId);
  setProfileMethod(profile.method || "rod");
  updateProfileDerivedValues();
  if (rerenderList) renderProfileList();
}

function openProfileModal(id = state.activeProfileId) {
  els.profileModal.classList.remove("is-hidden");
  els.profileModal.setAttribute("aria-hidden", "false");
  renderProfileMigrationNotice();
  editProfile(id || state.fishingProfiles[0]?.id || "");
  window.setTimeout(() => els.profileName.focus(), 0);
}

function closeProfileModal() {
  els.profileModal.classList.add("is-hidden");
  els.profileModal.setAttribute("aria-hidden", "true");
  state.profileEditingId = "";
  state.profileEditorBaseline = null;
}

function profileFormValues() {
  const mastery = wholeAmount(els.profileMastery.value);
  els.profileMastery.setCustomValidity(Number.isInteger(mastery) && mastery >= 0 && mastery <= 5000 ? "" : "Enter mastery from 0 to 5.000.");
  if (!els.profileForm.reportValidity()) return null;
  const method = els.profileMethod.value;
  const existing = state.fishingProfiles.find(item => item.id === state.profileEditingId) || null;
  const baseline = existing && state.profileEditorBaseline?.id === existing.id
    ? state.profileEditorBaseline
    : null;
  const now = new Date().toISOString();
  return {
    id: state.profileEditingId || newProfileId(),
    legacySourceId: existing?.legacySourceId ?? null,
    name: baseline && els.profileName.value === baseline.name ? existing.name : els.profileName.value,
    method,
    equipment: baseline && els.profileEquipmentText.value === baseline.equipment ? existing.equipment : els.profileEquipmentText.value,
    mastery: wholeAmount(els.profileMastery.value),
    fishingRank: els.profileFishingRank.value || null,
    fishingLevel: els.profileFishingRank.value ? Number(els.profileFishingLevel.value) : null,
    autoFishingReductionPercent: method === "rod" && els.profileAutoReductionPercent.value !== "" ? Number(els.profileAutoReductionPercent.value) : null,
    tradingRank: els.profileTradingRank.value || null,
    tradingLevel: els.profileTradingRank.value ? Number(els.profileTradingLevel.value) : null,
    notes: baseline && els.profileNotes.value === baseline.notes ? existing.notes : els.profileNotes.value,
    createdAtUtc: existing?.createdAtUtc ?? now,
    updatedAtUtc: existing?.updatedAtUtc ?? now,
  };
}

async function saveProfile(event) {
  event.preventDefault();
  const profile = profileFormValues();
  if (!profile) return;
  const profiles = state.fishingProfiles.some(item => item.id === profile.id)
    ? state.fishingProfiles.map(item => item.id === profile.id ? profile : item)
    : [...state.fishingProfiles, profile];
  const original = els.profileSave.textContent;
  els.profileSave.disabled = true;
  els.profileSave.textContent = "Saving…";
  try {
    await persistFishingProfiles(profiles, profile.id);
    state.captureProfileId = profile.id;
    applyProfileToCapture(state.fishingProfiles.find(item => item.id === profile.id));
    closeProfileModal();
    showToast("Fishing profile saved and selected.");
  } catch (error) {
    showToast(error.message, true);
  } finally {
    els.profileSave.disabled = false;
    els.profileSave.textContent = original;
  }
}

async function deleteProfile() {
  const profile = state.fishingProfiles.find(item => item.id === state.profileEditingId);
  if (!profile || !window.confirm(`Delete the profile \"${profile.name}\"? Saved hauls keep their profile details.`)) return;
  const profiles = state.fishingProfiles.filter(item => item.id !== profile.id);
  const nextActive = state.activeProfileId === profile.id ? (profiles[0]?.id || null) : state.activeProfileId;
  try {
    await persistFishingProfiles(profiles, nextActive);
    const next = state.fishingProfiles.find(item => item.id === nextActive) || null;
    state.captureProfileId = next?.id || "";
    if (next) applyProfileToCapture(next);
    else renderCaptureProfileOptions();
    editProfile(next?.id || "");
    showToast("Fishing profile deleted.");
  } catch (error) {
    showToast(error.message, true);
  }
}

function normalizeRgb(value) {
  if (typeof value === "number") return value;
  if (typeof value === "string") {
    if (/^0x/i.test(value)) return Number.parseInt(value.slice(2), 16);
    if (value.includes(",")) {
      const [r, g, b] = value.split(",").map(Number);
      return (r << 16) | (g << 8) | b;
    }
    return Number(value);
  }
  return Number(value?.rgb ?? value?.rgb_u32 ?? value?.zoneRgb);
}

function depthKey(zone) {
  const given = String(zone?.depth || zone?.waterType || "").trim().toLowerCase().replace(/\s+/g, "-");
  if (given) return given === "unspecified" ? "open-sea" : given;
  const name = String(zone?.name || "").toLowerCase();
  const depth = name.match(/depth\s*([1-5])/);
  if (depth) return `depth-${depth[1]}`;
  if (/(river|lake|pond|swamp|inland|waterfall|hot spring|pavilion|oasis|terrain|warehouse|monastery|forest|cave)/.test(name)) return "inland";
  if (/(coast|beach|dock|wharf|offshore|island|archipelago)/.test(name)) return "coast";
  return "open-sea";
}

function inferZoneRole(zone) {
  const explicit = String(zone?.zoneRole || zone?.zone_role || "").trim();
  if (explicit) return explicit;
  const name = String(zone?.name || zone?.label || "").toLowerCase();
  if (name === "out-of-bounds" || name === "out of bounds") return "out-of-bounds";
  if (name === "unknown") return "unknown";
  if (/\b(default|terrain default)\b/.test(name)) return "broad-default";
  return "named-table";
}

function normalizeBootstrap(raw) {
  const map = raw.map || raw.meta || {};
  state.map.width = Number(map.width || map.image_size_x || 11560);
  state.map.height = Number(map.height || map.image_size_y || 10540);
  state.map.tileSize = Number(map.tileSize || map.tile_size_px || 512);
  const transform = map.worldTransform || map.world_transform || {};
  const left = finiteNumberOrNull(transform.left);
  const top = finiteNumberOrNull(transform.top);
  const sectorPerPixel = finiteNumberOrNull(transform.sectorPerPixel);
  const positionFactor = finiteNumberOrNull(transform.positionFactor);
  state.map.worldTransform = left != null && top != null && sectorPerPixel > 0 && positionFactor > 0
    ? { left, top, sectorPerPixel, positionFactor } : null;

  const zones = Array.isArray(raw.zones) ? raw.zones : [];
  state.zones = zones.map(zone => {
    const rgb = normalizeRgb(zone);
    const center = zone.center || (Number.isFinite(zone.x) ? { x: zone.x, y: zone.y } : null);
    const rawEvidencePoint = zone.evidencePoint || zone.evidence_point || null;
    const rawEvidenceClusters = Array.isArray(zone.evidenceClusters)
      ? zone.evidenceClusters
      : rawEvidencePoint ? [rawEvidencePoint] : [];
    const evidenceClusters = rawEvidenceClusters
      .filter(point => Number.isFinite(Number(point?.x)) && Number.isFinite(Number(point?.y)))
      .map(point => ({ ...point, x: Number(point.x), y: Number(point.y) }));
    const items = Array.isArray(zone.items) ? zone.items : [];
    return {
      ...zone,
      rgb,
      name: zone.name || zone.label || rgbToText(rgb),
      zoneRole: inferZoneRole(zone),
      active: zone.active !== false,
      exact: zone.exact ?? zone.exactRgbConfirmed ?? zone.exact_rgb_confirmed,
      center: center && Number.isFinite(Number(center.x)) && Number.isFinite(Number(center.y)) ? { x: Number(center.x), y: Number(center.y) } : null,
      evidencePoint: evidenceClusters[0] || null,
      evidenceClusters,
      items,
      methods: Array.isArray(zone.methods) ? zone.methods : [...new Set(items.map(item => item.method || item.catchMethod).filter(Boolean))],
      depth: depthKey(zone),
      dataKnown: Boolean(zone.dataKnown ?? zone.data_known ?? items.length),
      hasRelic: zone.hasRelic ?? zone.has_relic ?? (items.length ? items.some(item => Number(item.itemId) === 40218) : null),
      redSpeciesCount: finiteNumberOrNull(zone.redSpeciesCount ?? zone.red_species_count ?? (items.length ? items.filter(item => item.isFish !== false && String(item.grade).toLowerCase() === "prize").length : null)),
      estimatedValue: finiteNumberOrNull(zone.estimatedValue ?? zone.estimated_value),
      searchTerms: String(zone.searchTerms || items.map(item => item.name || item.label).join(" ")).toLowerCase(),
    };
  }).filter(zone => Number.isFinite(zone.rgb));
  state.zoneByRgb = new Map(state.zones.map(zone => [zone.rgb, zone]));

  const nodes = Array.isArray(raw.locationNodes) ? raw.locationNodes : Array.isArray(raw.nodes) ? raw.nodes : [];
  state.nodes = nodes.map(node => {
    const rawZoneRgb = node.zoneRgb ?? node.zone_rgb;
    const pixel = node.pixel || {};
    const name = String(node.name || node.label || "").trim();
    const label = String(node.label || node.name || "").trim();
    return {
      ...node,
      name,
      label,
      displayName: label || name,
      kind: String(node.nodeTypeLabel || node.kind || node.type || "Node").trim(),
      zoneRgb: rawZoneRgb == null || rawZoneRgb === "" ? Number.NaN : normalizeRgb(rawZoneRgb),
      zoneName: String(node.zoneName || node.zone_name || "").trim(),
      x: Number(node.x ?? pixel.x),
      y: Number(node.y ?? pixel.y),
    };
  }).filter(node => node.name);

  const fish = Array.isArray(raw.fish) ? raw.fish : Array.isArray(raw.catalog) ? raw.catalog : [];
  state.fish = fish.map(item => ({
    ...item,
    itemId: Number(item.itemId ?? item.id),
    name: item.name || item.label || String(item.itemId ?? item.id),
    price: Number(item.price ?? item.priceRaw ?? item.vendorPrice ?? item.buyPrice ?? 0),
  })).filter(item => Number.isFinite(item.itemId));
  state.fishById = new Map(state.fish.map(item => [item.itemId, item]));
  state.mapFishNames = [...state.fish]
    .filter(item => item.name && item.itemId)
    .sort((a, b) => a.name.localeCompare(b.name) || a.itemId - b.itemId);
  if (els.mapFishSuggestions && !els.mapFishSuggestions.hidden) renderMapFishSuggestions();
  state.data = raw;
}

function rgbToText(rgb) {
  const n = Number(rgb) >>> 0;
  return `${(n >>> 16) & 255},${(n >>> 8) & 255},${n & 255}`;
}

function setSourceState(source = {}) {
  const status = String(source.status || source.mode || "").toLowerCase();
  const refreshing = source.refreshInProgress === true;
  const tables = source.tableRefresh || {};
  const live = status === "live" && !refreshing && !tables.errors?.length;
  els.sourceState.classList.toggle("is-live", live);
  els.sourceState.classList.toggle("is-cache", !live);
  const label = refreshing ? `Checking tables${tables.total ? ` · ${tables.checked || 0}/${tables.total}` : "…"}`
    : live ? "Source checked · coverage incomplete" : status === "live-partial" ? "Partially refreshed tables" : "Saved fishing tables";
  $("span:last-child", els.sourceState).textContent = label;
  const revision = source.revision || source.dataRevision || "";
  els.sourceState.ariaDescription = [label, source.fetchedAt ? `Checked: ${source.fetchedAt}` : "Check date unavailable", revision,
    source.message, "Community-source freshness does not certify complete current-game coverage."].filter(Boolean).join(" · ");
  if (els.mapAccuracyNote) {
    const gaps = state.data?.accuracyAudit?.unmappedFish || [];
    els.mapAccuracyNote.textContent = gaps.length
      ? `${gaps.length} known fish still lack verified map assignments. Exact boundaries and catch rates are not guaranteed.`
      : "Community tables may be incomplete. Ranking areas are not exact catch positions.";
    els.mapAccuracyNote.ariaDescription = gaps.map(item => item.name).join(" · ");
  }
}

function populateOptions() {
  els.fishOptions.innerHTML = state.fish.filter(item => item.name).sort((a,b) => a.name.localeCompare(b.name)).map(item => `<option value="${escapeHtml(item.name)}"></option>`).join("");
  if (document.activeElement === els.haulSpot) renderCaptureLocationSuggestions(els.haulSpot.value, true);
  renderCaptureLocationResolution();
}

// The launcher can only select an existing page in this retained document.
// Leave modal edits and pending map selections exactly where they are.
function navigateFromAtelier(page) {
  if (!document.documentElement.hasAttribute("data-atelier") ||
      !["map", "capture", "journal", "stats", "calendar"].includes(page)) return false;
  const tab = $(".nav-button[data-page=\"" + page + "\"]");
  if (!tab || !document.getElementById("page-" + page)) return false;
  if (tab.classList.contains("is-active")) return true;
  if (state.timePicker.target || state.pendingMapLocation ||
      $$('[role="dialog"], .cp-edit, .game-pin-slots').some(el => el.getClientRects().length)) {
    showToast("Finish the open selection or edit before switching Fishing pages.");
    return false;
  }
  if (page === "capture" && !state.captureInProgress &&
      !state.editingSessionId && !state.review && !state.files.length) beginNewHaul();
  else navigate(page);
  tab.focus({ preventScroll: true });
  return true;
}

function navigate(page) {
  if (page === "capture") state.captureInProgress = true;
  if (page !== "capture" && state.timePicker.target) closeTimePicker(false, false);
  window.BslGamePins?.close();
  dismissSalePicker();
  closeMapFilters();
  if (page !== "map" && state.pendingMapLocation) {
    state.pendingMapLocation = null;
    els.captureMapPrompt.classList.add("is-hidden");
  }
  $$(".page").forEach(node => node.classList.toggle("is-active", node.id === `page-${page}`));
  $$(".nav-button").forEach(node => {
    const active = node.dataset.page === page;
    node.classList.toggle("is-active", active);
    if (active) node.setAttribute("aria-current","page");
    else node.removeAttribute("aria-current");
  });
  updateDesktopScaling();
  if (page === "map") {
    window.requestAnimationFrame(() => {
      if (!state.map.initialized) homeMap({ mainland: true });
      else { const frame = renderMapVisibleFrame(); clampMap(frame); applyMapTransform(); renderTiles(); }
    });
  }
  if (page === "journal") loadJournal().catch(error => showToast(error.message, true));
  if (page === "stats") {
    const preserveHaul = document.documentElement.hasAttribute("data-atelier");
    Promise.all([loadSessions(), loadFishingProfiles({ preserveHaul })])
      .then(() => { refreshProfileOptions(); refreshEquipmentOptions(); renderStats(); })
      .catch(error => showToast(error.message, true));
  }
  if (page === "calendar") {
    renderSalesCalendar();
    loadSessions().then(renderSalesCalendar).catch(error => showToast(error.message, true));
  }
}

function setCaptureStyle(style) {
  const value = style === "active" ? "active" : "afk";
  els.haulStyle.value = value;
  $$(".style-option").forEach(button => {
    const active = button.dataset.style === value;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
  updateFishingMetrics();
}

function setCaptureEquipment(method, equipment) {
  const container = method === "harpoon" ? els.harpoonGear : els.rodGear;
  state.captureEquipment[method] = equipment;
  $$(".gear-option", container).forEach(button => {
    const active = button.dataset.equipment === equipment;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
  updateCaptureProfilePreview();
}

function padTimePart(value) {
  return String(Math.trunc(Number(value) || 0)).padStart(2, "0");
}

function localDateTimeParts(value) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return { date: "", time: "" };
  return {
    date: `${date.getFullYear()}-${padTimePart(date.getMonth() + 1)}-${padTimePart(date.getDate())}`,
    time: `${padTimePart(date.getHours())}:${padTimePart(date.getMinutes())}`,
  };
}

// Shared Fishing date cells, dial positions and short hand movement.
const fishingDateTimeUi = {
  days(month) {
    const [year,number] = month.split("-").map(Number);
    const first = new Date(Date.UTC(year,number-1,1)), offset = (first.getUTCDay()+6)%7;
    return Array.from({length:42},(_,index)=>{
      const date = new Date(Date.UTC(year,number-1,index-offset+1));
      return {key:date.toISOString().slice(0,10),day:date.getUTCDate(),outside:date.getUTCMonth()!==number-1};
    });
  },
  ticks(stage) {
    return Array.from({length:12},(_,index)=>({value:stage === "hour" ? index : index*5,
      label:stage === "hour" ? String(index || 12) : String(index*5).padStart(2,"0"),
      x:50+Math.sin(index*Math.PI/6)*37,y:50-Math.cos(index*Math.PI/6)*37}));
  },
  angle(previous,choice,stage) {
    const next = choice*(stage === "hour" ? 30 : 6);
    return previous == null ? next : previous+((next-previous+180)%360+360)%360-180;
  },
  animate(numbers) {
    if (!window.matchMedia("(prefers-reduced-motion: reduce)").matches) numbers.animate(
      [{opacity:.25,transform:"scale(.97)"},{opacity:1,transform:"none"}],
      {duration:280,easing:"cubic-bezier(.22,.65,.25,1)"});
  },
};

function bindFishingDial(host, options) {
  let drag = null;
  let frame = 0;
  let point = null;

  function follow(event) {
    const {dial, stage} = drag;
    const rect = dial.getBoundingClientRect();
    if (!rect.width || !rect.height) return;
    const dx = event.clientX - rect.left - rect.width / 2;
    const dy = event.clientY - rect.top - rect.height / 2;
    // The pivot has no direction. Keep the current mark until the pointer moves away.
    if (dx * dx + dy * dy <= 1) return;
    const steps = stage === "hour" ? 12 : 60;
    const position = (Math.atan2(dx, -dy) * steps / (2 * Math.PI) + steps) % steps;
    const value = Math.round(position) % steps;
    if (stage === "minute") {
      if (drag.heldMinute != null) {
        // Hold slightly past halfway so a small reversal between two ticks
        // doesn't flick the hand back. Measure across 59/00 the same way.
        const distance = Math.abs(position - drag.heldMinute);
        if (Math.min(distance, steps - distance) < 0.65) return;
      }
      drag.heldMinute = value;
    }
    if (options.value(stage) !== value) options.select(stage, value);
  }

  function cancel() {
    if (frame) window.cancelAnimationFrame(frame);
    frame = 0;
    point = null;
    if (!drag) return;
    const {dial, id} = drag;
    drag = null;
    dial.classList.remove("is-dragging", "dial-snapping", "minute-drag");
    if (dial.hasPointerCapture(id)) dial.releasePointerCapture(id);
  }

  host.addEventListener("pointerdown", event => {
    const dial = event.target.closest(".fishing-clock-dial");
    if (!dial || event.button !== 0 || !event.isPrimary || drag) return;
    const stage = options.stage();
    if (!stage) return;
    event.preventDefault();
    dial.focus({preventScroll:true});
    drag = {dial, id:event.pointerId, stage, heldMinute:null};
    dial.setPointerCapture(event.pointerId);
    dial.classList.add("is-dragging");
    if (stage === "minute") dial.classList.add("minute-drag");
    follow(event);
  }, true);
  host.addEventListener("pointermove", event => {
    if (drag?.id !== event.pointerId) return;
    point = event;
    if (!frame) frame = window.requestAnimationFrame(() => {
      frame = 0;
      if (!drag || options.stage() !== drag.stage) return cancel();
      // Latch immediately on press, then ease only the movement between ticks.
      drag.dial.classList.add("dial-snapping");
      follow(point);
    });
  });
  host.addEventListener("pointerup", event => {
    if (drag?.id !== event.pointerId) return;
    const stage = drag.stage;
    const active = options.stage() === stage;
    if (active) follow(event);
    cancel();
    if (active && stage === "hour") options.advance();
  });
  for (const type of ["pointercancel", "lostpointercapture"]) {
    host.addEventListener(type, event => { if (drag?.id === event.pointerId) cancel(); });
  }
  // Pointer release handles physical clicks. Leave keyboard clicks on the numbers intact.
  host.addEventListener("click", event => {
    if (event.detail && event.target.closest(".fishing-clock-dial")) {
      event.preventDefault();
      event.stopImmediatePropagation();
    }
  }, true);
  window.addEventListener("blur", cancel);
  return cancel;
}

let cancelCaptureDial;
let cancelSaleDial;

const captureStampDate = new Intl.DateTimeFormat("en-GB",{day:"numeric",month:"short",year:"numeric"});

function setCaptureClockValue(target, value = "") {
  const normalized = /^([01]\d|2[0-3]):[0-5]\d$/.test(String(value)) ? String(value) : "";
  const input = target === "end" ? els.haulEndTime : els.haulStartTime;
  const label = target === "end" ? els.haulEndTimeLabel : els.haulStartTimeLabel;
  const button = target === "end" ? els.haulEndTimeButton : els.haulStartTimeButton;
  input.value = normalized;
  const date = target === "end" ? els.haulEndDate.value : els.haulStartDate.value;
  const stamp = localDateTime(date,normalized);
  label.textContent = stamp ? normalized : "Choose date";
  button.querySelector("[data-stamp-date]").textContent = stamp ? captureStampDate.format(stamp) : "";
  button.setAttribute("aria-expanded", String(state.timePicker.target === target));
  button.setAttribute("aria-label",`${target === "end" ? "End" : "Start"}, ${stamp ? captureStampDate.format(stamp)+" "+normalized : "choose date and time"}`);
  button.classList.toggle("has-value", Boolean(stamp));
}

function setCaptureTimeMode(mode) {
  const normalized = mode === "range" ? "range" : "duration";
  if (normalized !== "range" && state.timePicker.target) closeTimePicker(false, false);
  state.captureTimeMode = normalized;
  els.haulTimeMode.value = normalized;
  $$('[data-time-mode]').forEach(button => {
    const active = button.dataset.timeMode === normalized;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
  els.haulDurationPanel.classList.toggle("is-hidden", normalized !== "duration");
  els.haulRangePanel.classList.toggle("is-hidden", normalized !== "range");
  updateCaptureTimeDisplays();
}

function resetCaptureTimeFields() {
  els.haulHours.value = "";
  els.haulMinutes.value = "";
  els.haulStartDate.value = "";
  els.haulEndDate.value = "";
  els.haulExcludedHours.value = "";
  els.haulExcludedMinutes.value = "";
  setCaptureClockValue("start", "");
  setCaptureClockValue("end", "");
  setCaptureTimeMode("duration");
}

function localDateTime(dateValue, timeValue) {
  const dateMatch = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dateValue || ""));
  const timeMatch = /^(\d{2}):(\d{2})$/.exec(String(timeValue || ""));
  if (!dateMatch || !timeMatch) return null;
  const value = new Date(
    Number(dateMatch[1]),
    Number(dateMatch[2]) - 1,
    Number(dateMatch[3]),
    Number(timeMatch[1]),
    Number(timeMatch[2]),
    0,
    0,
  );
  return Number.isNaN(value.getTime()) || value.getFullYear() !== Number(dateMatch[1])
    || value.getMonth() !== Number(dateMatch[2])-1 || value.getDate() !== Number(dateMatch[3])
    || value.getHours() !== Number(timeMatch[1]) || value.getMinutes() !== Number(timeMatch[2]) ? null : value;
}

function captureTimeDetails() {
  const recorded = fishingActivity?.capture();
  if (recorded) return recorded;
  if (state.captureTimeMode !== "range") {
    const rawHours = String(els.haulHours.value || "").trim();
    const rawMinutes = String(els.haulMinutes.value || "").trim();
    if (!rawHours && !rawMinutes) return { durationMinutes: null, excludedMinutes: 0, startedAt: null, endedAt: null };
    const hours = Number(rawHours || 0);
    const minutes = Number(rawMinutes || 0);
    if (!Number.isInteger(hours) || !Number.isInteger(minutes) || hours < 0 || minutes < 0 || minutes > 59) {
      return { error: "Enter a valid duration in whole hours and minutes.", focus: els.haulHours };
    }
    const durationMinutes = hours * 60 + minutes;
    if (durationMinutes > MAX_SESSION_MINUTES) return { error: "A fishing session can be at most 7 days.", focus: els.haulHours };
    return { durationMinutes: durationMinutes || null, excludedMinutes: 0, startedAt: null, endedAt: null };
  }

  const values = [els.haulStartDate.value, els.haulStartTime.value, els.haulEndDate.value, els.haulEndTime.value];
  const rawExcludedHours = String(els.haulExcludedHours.value || "").trim();
  const rawExcludedMinutes = String(els.haulExcludedMinutes.value || "").trim();
  const hasAny = values.some(Boolean) || Boolean(rawExcludedHours || rawExcludedMinutes);
  if (!hasAny) return { durationMinutes: null, excludedMinutes: 0, startedAt: null, endedAt: null };
  if (!values.every(Boolean)) {
    const missingControl = !els.haulStartDate.value ? els.haulStartTimeButton
      : !els.haulStartTime.value ? els.haulStartTimeButton
      : !els.haulEndDate.value ? els.haulEndTimeButton
      : els.haulEndTimeButton;
    return { incomplete: true, error: "Choose both the start and end date and time.", focus: missingControl };
  }
  const started = localDateTime(els.haulStartDate.value, els.haulStartTime.value);
  const ended = localDateTime(els.haulEndDate.value, els.haulEndTime.value);
  if (!started || !ended) return { error: "Choose valid start and end times.", focus: els.haulStartTimeButton };
  const grossMinutes = Math.round((ended.getTime() - started.getTime()) / 60000);
  if (grossMinutes <= 0) return { error: "The end time must be later than the start time.", focus: els.haulEndTimeButton };
  if (grossMinutes > MAX_SESSION_MINUTES) return { error: "A fishing session can be at most 7 days.", focus: els.haulEndTimeButton };
  const excludedHours = Number(rawExcludedHours || 0);
  const excludedMinutePart = Number(rawExcludedMinutes || 0);
  if (!Number.isInteger(excludedHours) || !Number.isInteger(excludedMinutePart) || excludedHours < 0 || excludedMinutePart < 0 || excludedMinutePart > 59) {
    return { error: "Enter valid whole hours and minutes to subtract.", focus: els.haulExcludedHours };
  }
  const excludedMinutes = excludedHours * 60 + excludedMinutePart;
  if (excludedMinutes >= grossMinutes) {
    return { error: "Time away must be shorter than the full start-to-end period.", focus: els.haulExcludedHours };
  }
  const durationMinutes = grossMinutes - excludedMinutes;
  return {
    durationMinutes,
    excludedMinutes,
    startedAt: started.toISOString(),
    endedAt: ended.toISOString(),
    caughtAt: ended.toISOString(),
  };
}

function updateCaptureTimeDisplays() {
  setCaptureClockValue("start",els.haulStartTime.value);
  setCaptureClockValue("end",els.haulEndTime.value);
  const directHours = Math.max(0, Number(els.haulHours.value || 0));
  const directMinutes = Math.max(0, Number(els.haulMinutes.value || 0));
  const directTotal = Number.isFinite(directHours + directMinutes) ? directHours * 60 + directMinutes : 0;
  els.haulDurationCalculated.textContent = directTotal > 0 && directMinutes <= 59 ? formatDuration(directTotal) : "—";

  const range = state.captureTimeMode === "range" ? captureTimeDetails() : null;
  els.haulRangePanel.classList.toggle("has-error", Boolean(range?.error && !range?.incomplete));
  els.haulRangeCalculated.textContent = range?.durationMinutes ? formatDuration(range.durationMinutes) : range?.error && !range?.incomplete ? "Check times" : "—";
}

function renderTimePickerFace() {
  const picker = state.timePicker;
  const isHour = picker.stage === "hour";
  els.timePickerNumbers.innerHTML = fishingDateTimeUi.ticks(picker.stage).map(entry =>
    `<button type="button" class="time-picker-number fishing-clock-number" data-clock-value="${entry.value}" style="left:${entry.x}%;top:${entry.y}%">${entry.label}</button>`).join("");
  els.timePickerDial.dataset.stage = picker.stage;
  els.timePickerDial.setAttribute("aria-label",isHour ? "Choose an hour" : "Choose a minute");
  updateTimePickerVisual();
}

function updateStagedStamp() {
  const picker = state.timePicker;
  const date = new Date(picker.pendingDate+"T12:00:00");
  $("[data-staged-stamp]",els.timePicker).textContent =
    captureStampDate.format(date) + " · " + padTimePart(picker.hour) + ":" + padTimePart(picker.minute);
}

function updateTimePickerVisual() {
  updateStagedStamp();
  const picker = state.timePicker;
  els.timePickerHour.textContent = padTimePart(picker.hour);
  els.timePickerMinute.textContent = padTimePart(picker.minute);
  els.timePickerHour.classList.toggle("is-active", picker.stage === "hour");
  els.timePickerMinute.classList.toggle("is-active", picker.stage === "minute");
  els.timePickerHour.setAttribute("aria-pressed", String(picker.stage === "hour"));
  els.timePickerMinute.setAttribute("aria-pressed", String(picker.stage === "minute"));
  const selectedValue = picker.stage === "hour" ? picker.hour % 12 : picker.minute;
  $$('[data-clock-value]', els.timePickerNumbers).forEach(label => label.classList.toggle("is-selected", Number(label.dataset.clockValue) === selectedValue));
  const period = $('[data-capture-periods]',els.timePicker), precision = $('[data-capture-precision]',els.timePicker);
  period.hidden = picker.stage !== "hour";precision.hidden = picker.stage !== "minute";
  for (const button of $$('[data-capture-period]',period)) button.setAttribute("aria-pressed",String(Number(button.dataset.capturePeriod)===Math.floor(picker.hour/12)*12));
  const minuteInput = $('[data-capture-minute]',precision);
  if (document.activeElement !== minuteInput) minuteInput.value = padTimePart(picker.minute);
  picker.handDegrees = fishingDateTimeUi.angle(picker.handDegrees,selectedValue,picker.stage);
  els.timePickerDial.style.setProperty("--angle",`${picker.handDegrees}deg`);
}

function renderCaptureCalendar() {
  const picker = state.timePicker;
  const month = new Date(picker.month+"-01T12:00:00");
  const panel = $('[data-capture-panel="date"]',els.timePicker);
  $(".capture-picker-month strong",panel).textContent = calendarMonthLabel.format(month);
  $(".capture-picker-days",panel).innerHTML = fishingDateTimeUi.days(picker.month).map(({key,day,outside})=>
    `<button type="button" data-capture-day="${key}" tabindex="${key === picker.calendarFocus ? 0 : -1}" aria-pressed="${key === picker.pendingDate}" aria-label="${calendarDayLabel.format(new Date(key+"T12:00:00"))}"${outside ? ' class="outside"' : ""}>${day}</button>`).join("");
}

function capturePickerStep(step) {
  const picker = state.timePicker;
  cancelCaptureDial?.();
  picker.step = step;
  for (const [selector,active] of [["[data-capture-back]",step === "date"],["[data-capture-time]",step === "time"]]) {
    $(selector,els.timePicker).setAttribute("aria-pressed",String(active));
  }
  updateStagedStamp();
  for (const panel of $$('[data-capture-panel]',els.timePicker)) panel.hidden = panel.dataset.capturePanel !== step;
  els.timePickerDone.hidden = step === "date";
  els.timePickerTitle.textContent = picker.target === "end" ? "End" : "Start";
  $('.capture-picker-error',els.timePicker).hidden = true;
  if (step === "date") {
    picker.calendarFocus = picker.pendingDate;
    picker.month = picker.pendingDate.slice(0,7);
    renderCaptureCalendar();
  } else {
    selectTimePickerStage("hour");
  }
  const panel = $(`[data-capture-panel="${step}"]`,els.timePicker);
  if (!window.matchMedia('(prefers-reduced-motion: reduce)').matches) panel.animate([{opacity:0,transform:'translateY(5px)'},{opacity:1,transform:'translateY(0)'}],{duration:170,easing:'cubic-bezier(.2,.7,.25,1)'});
  window.requestAnimationFrame(()=>{
    if (!picker.target || picker.step !== step) return;
    if (step === "date") $('[data-capture-day][tabindex="0"]',panel)?.focus({preventScroll:true});
    else els.timePickerDial.focus({preventScroll:true});
  });
}

function chooseCaptureDay(key) {
  state.timePicker.pendingDate = key;
  capturePickerStep("time");
}

function captureCalendarKey(event) {
  const button = event.target.closest('[data-capture-day]');
  if (!button) return;
  const shifts = {ArrowLeft:-1,ArrowRight:1,ArrowUp:-7,ArrowDown:7};
  let date = new Date(button.dataset.captureDay+"T12:00:00");
  if (Object.hasOwn(shifts,event.key)) date = calendarDate(date,shifts[event.key]);
  else if (event.key === "Home") date = calendarWeekRange(date).start;
  else if (event.key === "End") date = calendarWeekRange(date).end;
  else return;
  event.preventDefault();
  const picker = state.timePicker;
  picker.calendarFocus = localDateTimeParts(date).date;
  picker.month = picker.calendarFocus.slice(0,7);
  renderCaptureCalendar();
  $('[data-capture-day][tabindex="0"]',els.timePicker)?.focus();
}

function selectTimePickerStage(stage) {
  const next = stage === "minute" ? "minute" : "hour", changed = state.timePicker.stage !== next;
  cancelCaptureDial?.();
  state.timePicker.stage = next;
  renderTimePickerFace();
  if (changed) fishingDateTimeUi.animate(els.timePickerNumbers);
}

function openTimePicker(target) {
  if (state.timePicker.target === target) { closeTimePicker(false); return; }
  cancelCaptureDial?.();
  const input = target === "end" ? els.haulEndTime : els.haulStartTime;
  const existing = /^(\d{2}):(\d{2})$/.exec(input.value);
  const now = new Date();
  state.timePicker.target = target === "end" ? "end" : "start";
  state.timePicker.hour = existing ? Number(existing[1]) : now.getHours();
  state.timePicker.minute = existing ? Number(existing[2]) : now.getMinutes();
  // Stage the end-date fallback too, so opening/cancelling never edits the form.
  state.timePicker.pendingDate = (target === "end" ? els.haulEndDate.value || els.haulStartDate.value : els.haulStartDate.value) || localDateTimeParts(now).date;
  state.timePicker.handDegrees = null;
  updateCaptureTimeDisplays();
  els.timePicker.classList.toggle("is-end-time", state.timePicker.target === "end");
  els.timePickerNow.hidden = state.timePicker.target !== "end";
  els.timePickerBackdrop.classList.remove("is-hidden");
  els.timePickerBackdrop.setAttribute("aria-hidden", "false");
  capturePickerStep("date");
}

function setTimePickerNow() {
  const picker = state.timePicker;
  if (picker.target !== "end") return;
  const now = new Date();
  picker.pendingDate = localDateTimeParts(now).date;
  picker.hour = now.getHours();
  picker.minute = now.getMinutes();
  capturePickerStep("time");
  selectTimePickerStage("minute");
  els.timePickerDial.focus();
}

function closeTimePicker(commit = false, restoreFocus = true) {
  if (!state.timePicker.target) return;
  const target = state.timePicker.target;
  const restoreButton = target === "end" ? els.haulEndTimeButton : els.haulStartTimeButton;
  if (commit) {
    const picker = state.timePicker;
    const time = `${padTimePart(picker.hour)}:${padTimePart(picker.minute)}`;
    if (picker.step !== "time" || !localDateTime(picker.pendingDate,time)) {
      const error = $('.capture-picker-error',els.timePicker);
      error.textContent = "Choose a valid local time.";error.hidden = false;return;
    }
    (target === "end" ? els.haulEndDate : els.haulStartDate).value = picker.pendingDate;
    setCaptureClockValue(target, `${padTimePart(state.timePicker.hour)}:${padTimePart(state.timePicker.minute)}`);
  }
  cancelCaptureDial?.();
  state.timePicker.pendingDate = null;
  state.timePicker.target = "";
  els.timePickerDial.classList.remove("is-dragging");
  els.timePickerBackdrop.classList.add("is-hidden");
  els.timePickerBackdrop.setAttribute("aria-hidden", "true");
  updateCaptureTimeDisplays();
  if (restoreFocus) restoreButton.focus({preventScroll:true});
}

function updateHaulEditPresentation() {
  fishingActivity?.render();
  const editing = Boolean(state.editingSessionId);
  els.haulPageTitle.textContent = editing ? "Edit haul" : "Add a haul";
  els.haulPageDescription.textContent = editing
    ? "Correct the saved setup, location, time, or fish counts."
    : "Choose the setup, scan the tank, and check the recognized fish before saving.";
  els.cancelHaulEdit.classList.toggle("is-hidden", !editing);
  els.haulSaleField.classList.toggle("is-hidden", !editing);
  els.saveHaulLabel.textContent = "Save";
}

function clearCaptureReview() {
  state.review = null;
  setFiles([]);
  els.tankFiles.value = "";
  els.manualFish.value = "";
  renderReview();
}

function beginNewHaul() {
  state.editingSessionId = "";
  state.editingProfileDetached = false;
  state.pendingMapLocation = null;
  state.captureLocation = null;
  state.captureLastValidLocation = null;
  els.captureMapPrompt.classList.add("is-hidden");
  els.haulSpot.value = "";
  els.haulSoldAmount.value = "";
  els.haulSoldAmount.dataset.original = "";
  els.haulResourceLevel.value = "";
  els.haulKeep.value = "all";
  resetCaptureTimeFields();
  setCaptureStyle("afk");
  const profile = activeProfile();
  if (profile) applyProfileToCapture(profile);
  else {
    syncCaptureMethod("rod");
    state.captureProfileId = "";
    state.captureAutoFishingReductionPercent = 0;
    els.haulMastery.value = "";
    setCaptureEquipment("rod", state.captureEquipment.rod || "Balenos Rod");
    renderCaptureProfileOptions();
    updateFishingMetrics();
  }
  clearCaptureReview();
  renderCaptureLocationResolution();
  updateHaulEditPresentation();
  navigate("capture");
  $("#page-capture").scrollTop = 0;
}

function cancelHaulEditing() {
  state.captureInProgress = false;
  state.editingSessionId = "";
  state.editingProfileDetached = false;
  state.pendingMapLocation = null;
  clearCaptureReview();
  updateHaulEditPresentation();
  navigate("journal");
}

async function editSession(id) {
  let session = state.sessions.find(entry => String(entry.id) === String(id));
  if (!session) {
    try { session = await request(`/api/sessions/${encodeURIComponent(id)}`); }
    catch (error) { showToast(error.message, true); return; }
  }
  if (isLegacyAggregateSession(session)) {
    showToast("Imported v0.1.7 aggregate hauls are preserved read-only.", true);
    return;
  }
  const method = session.method === "harpoon" ? "harpoon" : "rod";
  const equipment = session.equipment || (method === "harpoon" ? "Thin Harpoon" : "Balenos Rod");
  const profileId = String(session.profileId || session.profile_id || session.setupId || session.setup_id || "");
  state.editingSessionId = String(session.id);
  fishingActivity?.editHaul(session.activity || null);
  const recordedSale = sessionSale(session);
  const recordedAmount = recordedSale?.finalAmount != null && recordedSale.details?.kind !== "estimated"
    ? String(recordedSale.finalAmount) : "";
  els.haulSoldAmount.value = recordedAmount === "" ? "" : number(recordedAmount);
  els.haulSoldAmount.dataset.original = recordedAmount;
  state.editingProfileDetached = false;
  state.pendingMapLocation = null;
  syncCaptureMethod(method);
  state.captureProfileId = state.fishingProfiles.some(profile => profile.id === profileId && profile.method === method) ? profileId : "";
  setCaptureEquipment(method, equipment);
  setCaptureStyle(session.style);
  els.haulMastery.value = session.mastery == null ? "" : number(session.mastery);
  const savedReduction = Number(session.autoFishingReductionPercent ?? session.auto_fishing_reduction_percent);
  const savedDelay = Number(session.autoFishingDelaySeconds ?? session.auto_fishing_delay_seconds);
  state.captureAutoFishingReductionPercent = method === "rod"
    ? (Number.isFinite(savedReduction) ? savedReduction : Number.isFinite(savedDelay) ? Math.max(0, Math.min(66.67, (1 - savedDelay / 180) * 100)) : 0)
    : 0;
  els.haulResourceLevel.value = method === "rod" ? String(session.resourceLevel || session.resource_level || "") : "";
  els.haulKeep.value = session.keepFrom ?? session.keep_from ?? "";
  const duration = Math.max(0, Number(session.durationMinutes ?? session.duration_minutes) || 0);
  const excluded = Math.max(0, Number(session.excludedMinutes ?? session.excluded_minutes) || 0);
  const startedAt = session.startedAt || session.started_at || "";
  const endedAt = session.endedAt || session.ended_at || "";
  if (startedAt && endedAt) {
    const startedParts = localDateTimeParts(startedAt);
    const endedParts = localDateTimeParts(endedAt);
    els.haulStartDate.value = startedParts.date;
    els.haulEndDate.value = endedParts.date;
    setCaptureClockValue("start", startedParts.time);
    setCaptureClockValue("end", endedParts.time);
    els.haulHours.value = "";
    els.haulMinutes.value = "";
    els.haulExcludedHours.value = excluded ? String(Math.floor(excluded / 60)) : "";
    els.haulExcludedMinutes.value = excluded % 60 ? String(excluded % 60) : "";
    setCaptureTimeMode("range");
  } else {
    els.haulStartDate.value = "";
    els.haulEndDate.value = "";
    setCaptureClockValue("start", "");
    setCaptureClockValue("end", "");
    els.haulHours.value = duration ? String(Math.floor(duration / 60)) : "";
    els.haulMinutes.value = duration % 60 ? String(duration % 60) : "";
    els.haulExcludedHours.value = "";
    els.haulExcludedMinutes.value = "";
    setCaptureTimeMode("duration");
  }

  const rgb = normalizeRgb(session.zoneRgb ?? session.zone_rgb);
  const zoneName = String(session.zoneName || session.zone_name || "Saved fishing table");
  const locationName = String(session.locationName || session.location_name || zoneName);
  const pointX = finiteNumberOrNull(session.point?.x ?? session.pointX ?? session.point_x);
  const pointY = finiteNumberOrNull(session.point?.y ?? session.pointY ?? session.point_y);
  const point = pointX != null && pointY != null ? { x: pointX, y: pointY } : null;
  const zone = state.zoneByRgb.get(rgb) || {
    rgb,
    name: zoneName,
    depth: session.depth || depthKey({ name: zoneName }),
    center: point,
    active: true,
    dataKnown: true,
  };
  const node = findNodeByInput(locationName);
  const captureLocation = {
    type: node ? "node" : point ? "map" : "zone",
    inputKey: captureInputKey(locationName),
    inputValue: locationName,
    locationName,
    node,
    zone: { ...zone, rgb, name: zoneName, depth: session.depth || zone.depth || depthKey(zone) },
    point,
    requiresExactClick: false,
    source: point ? "map-click" : "saved-session",
  };
  els.haulSpot.value = locationName;
  state.captureLocation = captureLocation;
  state.captureLastValidLocation = captureLocation;

  const verified = String(session.verificationStatus || session.verification_status || "").toLowerCase() === "verified";
  state.review = {
    catches: sessionCatches(session).map(item => ({ ...item, verified: true, source: "saved" })),
    tank: {},
    scan: {},
    review: {},
    recognizerVersion: "",
    contextResolvedSlots: 0,
    manuallyEdited: !verified,
    originalSource: session.source || "manual",
    originalVerificationStatus: session.verificationStatus || session.verification_status || "reviewed",
  };
  setFiles([]);
  els.tankFiles.value = "";
  els.manualFish.value = "";
  renderCaptureProfileOptions();
  updateFishingMetrics();
  renderCaptureLocationResolution();
  renderReview();
  updateHaulEditPresentation();
  navigate("capture");
  $("#page-capture").scrollTop = 0;
}

function bindNavigation() {
  $$(".nav-button").forEach(button => button.addEventListener("click", () => button.dataset.page === "capture" ? beginNewHaul() : navigate(button.dataset.page)));
  $$('[data-go]').forEach(button => button.addEventListener("click", () => button.dataset.go === "capture" ? beginNewHaul() : navigate(button.dataset.go)));
}

let journalRestore = null;
let journalRevealId = null;
let journalObserver = null;
function journalSetFilters(next) {
  Object.assign(state.journalFilters, next);
  els.journalDateFrom.value = next.from;
  els.journalDateTo.value = next.to;
  els.journalStatus.value = next.status;
  $$("[data-journal-mode]").forEach(button => {
    const active = button.dataset.journalMode === next.mode;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
}
function journalResetRestore() {
  journalRestore = null;
  journalRevealId = null;
  $("#journalRestore").classList.add("is-hidden");
}
function revealSavedHaul(session) {
  if (!session) return;
  journalRevealId = String(session.id);
  if (matchesJournalFilters(session)) return;
  const previous = {...state.journalFilters};
  const next = {...previous};
  const sale = sessionSale(session);
  const status = journalSaleStatus(session);
  if (next.mode === "sales" && status !== "sold") next.mode = "catches";
  if (next.mode === "catches" && next.status !== status) next.status = "all";
  const stamp = next.mode === "sales" ? sale?.soldAt : session.caughtAt || session.caught_at || session.createdAt || session.created_at;
  const time = new Date(stamp).getTime();
  if (next.from && (!Number.isFinite(time) || time < new Date(next.from + "T00:00:00").getTime())) next.from = "";
  if (next.to && (!Number.isFinite(time) || time > new Date(next.to + "T23:59:59.999").getTime())) next.to = "";
  journalRestore ??= previous;
  journalSetFilters(next);
  $("#journalRestore").classList.remove("is-hidden");
}
function bindJournal() {
  $("#journalRestore").addEventListener("click", () => {
    if (!journalRestore) return;
    journalSetFilters(journalRestore);
    journalResetRestore();
    renderJournal();
    $(".journal-view-switch .is-active").focus();
  });
  const bar = $(".journal-filter-bar");
  bar.addEventListener("change", journalResetRestore, true);
  bar.addEventListener("click", event => { if (event.target.closest("button")) journalResetRestore(); }, true);
  $$('[data-journal-mode]').forEach(button => button.addEventListener("click", () => {
    state.journalFilters.mode = button.dataset.journalMode === "sales" ? "sales" : "catches";
    $$('[data-journal-mode]').forEach(other => {
      const active = other === button;
      other.classList.toggle("is-active", active);
      other.setAttribute("aria-pressed", String(active));
    });
    renderJournal();
  }));
  [els.journalDateFrom, els.journalDateTo].forEach(control => control.addEventListener("change", () => {
    state.journalFilters.from = els.journalDateFrom.value;
    state.journalFilters.to = els.journalDateTo.value;
    renderJournal();
  }));
  els.journalStatus.addEventListener("change", () => {
    state.journalFilters.status = els.journalStatus.value;
    renderJournal();
  });
  els.journalClearFilters.addEventListener("click", () => {
    state.journalFilters.from = "";
    state.journalFilters.to = "";
    els.journalDateFrom.value = "";
    els.journalDateTo.value = "";
    renderJournal();
  });
  els.saleClose.addEventListener("click", closeSalePlanner);
  els.saleBackdrop.addEventListener("pointerdown", event => {
    if (event.target === els.saleBackdrop) closeSalePlanner();
    else if (openSalePicker && !openSalePicker.panel.contains(event.target)
      && !openSalePicker.button.contains(event.target)) dismissSalePicker();
  });
  els.saleModal.addEventListener("scroll", positionSalePicker);
  window.addEventListener("resize", positionSalePicker);
  els.saleTraders.addEventListener("change", event => {
    if (event.target.matches("[data-sale-origin]")) changeSaleOrigin(event.target.value);
    else if (event.target.closest(".sale-channel-controls")) changeSaleChannelField(event.target);
    else changeSaleTrader(event);
  });
  els.saleTraders.addEventListener("click", event => {
    const picker = event.target.closest("[data-sale-picker]");
    if (picker) showSalePicker(picker);
    const channel = event.target.closest("[data-sale-channel]");
    if (channel) selectSaleMarket(Number(channel.dataset.saleChannel), true);
    if (event.target.closest("[data-pin-sale-channel]")) toggleSaleChannelPin();
    const plan = event.target.closest("[data-sale-plan]");
    if (plan && !state.salePlanner.saving) {
      state.salePlanner.planMode = plan.dataset.salePlan;
      updateSaleDecisionTotals();
    }
    if (event.target.closest("[data-sale-all-offers]") && !state.salePlanner.saving) {
      state.salePlanner.showAllOffers = !state.salePlanner.showAllOffers;
      updateSaleDecisionTotals();
    }
  });
  els.saleTraders.addEventListener("keydown", handleSalePickerKey);
  els.saleOffers.addEventListener("input", editSaleQuote);
  els.saleOffers.addEventListener("keydown", event => {
    if (event.key === "Enter" && event.target.matches("[data-quote]")) event.target.blur();
  });
  els.saleOffers.addEventListener("focusout", event => {
    recordSaleQuoteObservation(event);
    formatSaleQuoteField(event);
  });
  els.saleOffers.addEventListener("click", chooseSaleTrader);
  els.saleClock.addEventListener("click", onSaleClockClick);
  els.saleClock.addEventListener("change", onSaleClockChange);
  bindSaleClockPointer();
  els.saleSave.addEventListener("click", () => saveRecordedSale("actual"));
  els.saleEstimate.addEventListener("click", () => saveRecordedSale("estimated"));
  els.saleDelete.addEventListener("click", deleteRecordedSale);
  document.addEventListener("keydown", event => {
    if (event.key !== "Escape" || els.saleBackdrop.classList.contains("is-hidden")) return;
    if (openSalePicker) {
      event.preventDefault();
      dismissSalePicker(true);
    } else closeSalePlanner();
  });
}

function bindProfiles() {
  els.profileButton.addEventListener("click", () => openProfileModal());
  els.haulProfileManage.addEventListener("click", () => openProfileModal(state.captureProfileId || state.activeProfileId));
  els.profileClose.addEventListener("click", closeProfileModal);
  els.profileCancel.addEventListener("click", closeProfileModal);
  els.profileNew.addEventListener("click", () => editProfile(""));
  els.profileMigrationCopy.addEventListener("click", copyLegacyMigrationBackupPath);
  els.profileDelete.addEventListener("click", deleteProfile);
  els.profileForm.addEventListener("submit", saveProfile);
  $$('[data-profile-method]').forEach(button => button.addEventListener("click", () => setProfileMethod(button.dataset.profileMethod)));
  els.profileEquipmentText.addEventListener("input", () => {
    els.profileEquipment.value = els.profileEquipmentText.value;
    renderProfileEquipmentOptions();
  });
  els.profileAutoReductionPercent.addEventListener("input", updateProfileDerivedValues);
  els.profileFishingRank.addEventListener("change", updateProfileDerivedValues);
  els.profileTradingRank.addEventListener("change", updateProfileDerivedValues);
  els.profileTradingLevel.addEventListener("input", updateProfileDerivedValues);
  els.profileModal.addEventListener("pointerdown", event => {
    if (event.target === els.profileModal) closeProfileModal();
  });
  document.addEventListener("keydown", event => {
    if (event.key === "Escape" && !els.profileModal.classList.contains("is-hidden")) closeProfileModal();
  });
}

function bindMethodSwitches() {
  $$('[data-method-switch]').forEach(switcher => {
    const scope = switcher.dataset.methodSwitch;
    $$('[data-method]', switcher).forEach(button => button.addEventListener("click", () => {
      const method = button.dataset.method;
      state.method[scope] = method;
      $$('[data-method]', switcher).forEach(other => {
        other.classList.toggle("is-active", other === button);
        if (scope === "map") other.setAttribute("aria-pressed", String(other === button));
      });
      if (scope === "map") {
        applyMapFilters();
        if (state.selectedZone) loadSpotDetails(state.selectedZone.rgb);
      }
      if (scope === "capture") {
        els.rodGear.classList.toggle("is-hidden", method !== "rod");
        els.harpoonGear.classList.toggle("is-hidden", method !== "harpoon");
        if (state.editingSessionId) state.editingProfileDetached = true;
        state.captureProfileId = "";
        const matchingProfile = activeProfile()?.method === method ? activeProfile() : null;
        state.captureAutoFishingReductionPercent = method === "rod" ? Number(matchingProfile?.autoFishingReductionPercent || 0) : 0;
        renderCaptureProfileOptions();
        updateFishingMetrics();
      }
      if (scope === "stats") {
        state.statsSelected = null;
        refreshProfileOptions();
        refreshEquipmentOptions();
        renderStats();
      }
    }));
  });
}

function measureMapVisibleFrame() {
  const viewportWidth = Math.max(0, Number(els.mapViewport?.clientWidth) || 0);
  const viewportHeight = Math.max(0, Number(els.mapViewport?.clientHeight) || 0);
  const fullFrame = {
    left: 0, top: 0, right: viewportWidth, bottom: viewportHeight,
    width: viewportWidth, height: viewportHeight,
    centerX: viewportWidth / 2, centerY: viewportHeight / 2,
  };
  if (!viewportWidth || !viewportHeight || typeof els.mapViewport?.getBoundingClientRect !== "function") return fullFrame;

  const viewportRect = els.mapViewport.getBoundingClientRect();
  const viewportLeft = Number(viewportRect.left) || 0;
  const viewportTop = Number(viewportRect.top) || 0;
  const renderedWidth = Number(viewportRect.width) || (Number(viewportRect.right) - viewportLeft) || viewportWidth;
  const renderedHeight = Number(viewportRect.height) || (Number(viewportRect.bottom) - viewportTop) || viewportHeight;
  if (!(renderedWidth > 0) || !(renderedHeight > 0)) return fullFrame;
  const viewportRight = Number(viewportRect.right) || viewportLeft + renderedWidth;
  const viewportBottom = Number(viewportRect.bottom) || viewportTop + renderedHeight;
  const scaleX = viewportWidth / renderedWidth;
  const scaleY = viewportHeight / renderedHeight;
  const frame = { left: 0, top: 0, right: viewportWidth, bottom: viewportHeight };

  const dockedOverlays = [els.mapTools];
  if (!els.spotDrawer?.classList?.contains?.("is-closed")) dockedOverlays.push(els.spotDrawer);
  for (const overlay of dockedOverlays) {
    if (typeof overlay?.getBoundingClientRect !== "function") continue;
    const rect = overlay.getBoundingClientRect();
    const rawLeft = Number(rect.left);
    const rawTop = Number(rect.top);
    const rawRight = Number(rect.right);
    const rawBottom = Number(rect.bottom);
    if (![rawLeft, rawTop, rawRight, rawBottom].every(Number.isFinite)) continue;
    const left = Math.max(0, (Math.max(viewportLeft, rawLeft) - viewportLeft) * scaleX);
    const top = Math.max(0, (Math.max(viewportTop, rawTop) - viewportTop) * scaleY);
    const right = Math.min(viewportWidth, (Math.min(viewportRight, rawRight) - viewportLeft) * scaleX);
    const bottom = Math.min(viewportHeight, (Math.min(viewportBottom, rawBottom) - viewportTop) * scaleY);
    const width = Math.max(0, right - left);
    const height = Math.max(0, bottom - top);
    if (!width || !height) continue;

    // The responsive layout docks panels vertically on desktop/tablet and
    // horizontally on narrow screens. Coverage identifies the rendered dock
    // direction without duplicating CSS breakpoints in map geometry code.
    if (height / viewportHeight >= width / viewportWidth) {
      if (left <= viewportWidth - right) frame.left = Math.max(frame.left, right);
      else frame.right = Math.min(frame.right, left);
    } else if (top <= viewportHeight - bottom) frame.top = Math.max(frame.top, bottom);
    else frame.bottom = Math.min(frame.bottom, top);
  }

  if (frame.right <= frame.left || frame.bottom <= frame.top) return fullFrame;
  return {
    ...frame,
    width: frame.right - frame.left,
    height: frame.bottom - frame.top,
    centerX: (frame.left + frame.right) / 2,
    centerY: (frame.top + frame.bottom) / 2,
  };
}

function renderMapVisibleFrame(frame = measureMapVisibleFrame()) {
  state.map.visibleFrame = { ...frame };
  if (els.mapVisibleFrame?.style) {
    els.mapVisibleFrame.style.left = `${frame.left}px`;
    els.mapVisibleFrame.style.top = `${frame.top}px`;
    els.mapVisibleFrame.style.width = `${frame.width}px`;
    els.mapVisibleFrame.style.height = `${frame.height}px`;
  }
  return frame;
}

function preserveMapVisibleFrame(change) {
  const before = measureMapVisibleFrame();
  const worldCenter = state.map.initialized && state.map.scale > 0 && before.width > 0 && before.height > 0
    ? { x: (before.centerX - state.map.offsetX) / state.map.scale, y: (before.centerY - state.map.offsetY) / state.map.scale }
    : null;
  change();
  const after = renderMapVisibleFrame();
  if (!worldCenter || after.width <= 0 || after.height <= 0) return after;
  state.map.offsetX = after.centerX - worldCenter.x * state.map.scale;
  state.map.offsetY = after.centerY - worldCenter.y * state.map.scale;
  state.map.minScale = Math.max(.01, Math.min(after.width / state.map.width, after.height / state.map.height) * .95);
  clampMap(after);
  applyMapTransform();
  renderTiles(true);
  renderSpotPoints(state.filteredZones);
  renderSettlementMarkers();
  return after;
}

function setSpotDrawerOpen(open) {
  const shouldOpen = Boolean(open);
  const isOpen = !els.spotDrawer.classList.contains("is-closed");
  if (isOpen === shouldOpen) return renderMapVisibleFrame();
  return preserveMapVisibleFrame(() => els.spotDrawer.classList.toggle("is-closed", !shouldOpen));
}

function homeMap({ mainland = false } = {}) {
  const frame = renderMapVisibleFrame();
  const overview = Math.min(frame.width / state.map.width, frame.height / state.map.height) * .97;
  state.map.minScale = Math.max(.01, overview * .98);
  // Start near Heidel with the Velia coast visible above it. Keep the
  // whole atlas available via Fit map and manual zooming.
  const scale = mainland
    ? Math.min(state.map.maxScale, Math.max(overview, Math.min(frame.width / 4300, frame.height / 3030)))
    : overview;
  state.map.scale = scale;
  state.map.offsetX = frame.centerX - state.map.width * (mainland ? .63 : .5) * scale;
  state.map.offsetY = frame.centerY - state.map.height * (mainland ? .68 : .5) * scale;
  if (mainland) clampMap(frame);
  state.map.initialized = true;
  applyMapTransform();
  renderTiles(true);
}

function clampMap(frame = measureMapVisibleFrame()) {
  const { width, height } = state.map;
  const scaledW = width * state.map.scale;
  const scaledH = height * state.map.scale;
  const edgeX = Math.min(150, frame.width * .18);
  const edgeY = Math.min(150, frame.height * .18);
  if (scaledW <= frame.width) state.map.offsetX = frame.left + (frame.width - scaledW) / 2;
  else state.map.offsetX = Math.min(frame.left + edgeX, Math.max(frame.right - scaledW - edgeX, state.map.offsetX));
  if (scaledH <= frame.height) state.map.offsetY = frame.top + (frame.height - scaledH) / 2;
  else state.map.offsetY = Math.min(frame.top + edgeY, Math.max(frame.bottom - scaledH - edgeY, state.map.offsetY));
}

function applyMapTransform() {
  const positionTile = image => {
    const worldX = Number(image.dataset.worldX);
    const worldY = Number(image.dataset.worldY);
    const worldSize = Number(image.dataset.worldSize);
    if (![worldX, worldY, worldSize].every(Number.isFinite)) return;
    image.style.left = `${state.map.offsetX + worldX * state.map.scale}px`;
    image.style.top = `${state.map.offsetY + worldY * state.map.scale}px`;
    image.style.width = `${worldSize * state.map.scale + .75}px`;
    image.style.height = `${worldSize * state.map.scale + .75}px`;
  };
  [state.map.overviewTiles, state.map.fallbackTiles, state.map.tiles, state.map.regionTiles, state.map.highlightTiles]
    .forEach(collection => collection.forEach(positionTile));
  $$("[data-map-world-x][data-map-world-y]", els.mapWorld).forEach(node => {
    const worldX = Number(node.dataset.mapWorldX);
    const worldY = Number(node.dataset.mapWorldY);
    if (!Number.isFinite(worldX) || !Number.isFinite(worldY)) return;
    node.style.left = `${state.map.offsetX + worldX * state.map.scale}px`;
    node.style.top = `${state.map.offsetY + worldY * state.map.scale}px`;
  });
}

function zoomMap(factor, anchorX = null, anchorY = null) {
  const frame = measureMapVisibleFrame();
  if (!Number.isFinite(anchorX)) anchorX = frame.centerX;
  if (!Number.isFinite(anchorY)) anchorY = frame.centerY;
  const old = state.map.scale;
  const next = Math.max(state.map.minScale, Math.min(state.map.maxScale, old * factor));
  if (Math.abs(next - old) < .00001) return;
  const worldX = (anchorX - state.map.offsetX) / old;
  const worldY = (anchorY - state.map.offsetY) / old;
  state.map.scale = next;
  state.map.offsetX = anchorX - worldX * next;
  state.map.offsetY = anchorY - worldY * next;
  clampMap();
  applyMapTransform();
  renderTiles();
  renderSpotPoints(state.filteredZones);
  renderSettlementMarkers();
}

function tileLevelForScale(scale) {
  const current = state.map.tileLevel;
  if (current === 0 && scale >= .78) return 0;
  if (current === 1 && scale >= .24 && scale < 1) return 1;
  if (current === 2 && scale >= .09 && scale < .30) return 2;
  if (current === 3 && scale < .13) return 3;
  if (scale < .11) return 3;
  if (scale < .26) return 2;
  if (scale < .90) return 1;
  return 0;
}

function mapLayerTileUrl(template, level, x, y, rgb = null, color = "30ff60") {
  return String(template || "")
    .replace("{z}", String(level))
    .replace("{x}", String(x))
    .replace("{y}", String(y))
    .replace("{rgb}", rgb == null ? "" : encodeURIComponent(rgbToText(rgb)))
    .replace("{color}", encodeURIComponent(color));
}

function tableHighlightColor(zone) {
  const redCount = Number(methodMetric(zone, "redSpeciesCount", state.method.map) || 0);
  if (redCount >= 5) return "ff416d";
  if (redCount === 4) return "f0527b";
  if (redCount === 3) return "e49a3a";
  if (redCount === 2) return "d8b659";
  if (redCount === 1) return "52d6ca";
  return "8a9497";
}

function ensureMapTile(collection, key, container, className, src, x, y, tileWorld, opacity = null, priority = "auto", onReady = null, deferReveal = false) {
  if (collection.has(key)) return;
  const image = new Image();
  image.className = className;
  image.alt = "";
  image.draggable = false;
  image.decoding = "async";
  image.fetchPriority = priority;
  image.dataset.loaded = "false";
  image.dataset.level = String(key).split("/")[0];
  image.dataset.worldX = String(x * tileWorld);
  image.dataset.worldY = String(y * tileWorld);
  image.dataset.worldSize = String(tileWorld);
  image.style.left = `${state.map.offsetX + x * tileWorld * state.map.scale}px`;
  image.style.top = `${state.map.offsetY + y * tileWorld * state.map.scale}px`;
  image.style.width = `${tileWorld * state.map.scale + .75}px`;
  image.style.height = `${tileWorld * state.map.scale + .75}px`;
  const targetOpacity = Number.isFinite(Number(opacity)) ? Number(opacity) : 1;
  image.style.opacity = "0";
  if (deferReveal) {
    image.dataset.targetOpacity = String(targetOpacity);
    image.style.visibility = "hidden";
    image.style.transition = "none";
  }
  const fail = () => {
    if (collection.get(key) !== image) return;
    // Keep a failed pending tile as a marker until the requested coverage changes.
    // This avoids a retry loop and, critically, does not retire the visible fallback.
    if (deferReveal) image.dataset.failed = "true";
    else collection.delete(key);
    image.remove();
    if (onReady) onReady(false);
  };
  image.addEventListener("load", () => {
    const reveal = () => {
      if (collection.get(key) !== image) return;
      image.dataset.loaded = "true";
      if (!deferReveal) image.style.opacity = String(targetOpacity);
      if (onReady) onReady(true);
    };
    if (typeof image.decode === "function") image.decode().then(reveal, deferReveal ? fail : reveal);
    else reveal();
  }, { once: true });
  image.addEventListener("error", fail, { once: true });
  container.appendChild(image);
  collection.set(key, image);
  image.src = src;
}

function pruneMapTiles(collection, wanted) {
  for (const [key, image] of collection) {
    if (!wanted.has(key)) {
      image.remove();
      collection.delete(key);
    }
  }
}

const mapOverlayCoverage = new WeakMap();

function prepareMapOverlayTiles(collection, identity) {
  let coverage = mapOverlayCoverage.get(collection);
  if (!coverage || coverage.identity !== identity) {
    // Different masks, display rules or selected regions must never be fallbacks.
    pruneMapTiles(collection, new Set());
    coverage = { identity, level: null };
    mapOverlayCoverage.set(collection, coverage);
  }
  return coverage;
}

function commitMapOverlayTiles(collection, coverage, level, wanted, required) {
  const ready = [...required].every(key => collection.get(key)?.dataset.loaded === "true");
  if (coverage.level == null || coverage.level === level || ready) coverage.level = level;
  const retained = new Set(wanted);
  for (const [key, image] of collection) {
    const visible = Number(image.dataset.overlayLevel) === coverage.level && image.dataset.loaded === "true";
    // All visibility changes happen together, without opacity transitions. Pending
    // zoom levels never paint over the old level while their neighbours are loading.
    image.style.visibility = visible ? "inherit" : "hidden";
    image.style.opacity = visible ? image.dataset.targetOpacity : "0";
    if (coverage.level !== level && visible) retained.add(key);
  }
  pruneMapTiles(collection, retained);
}

function mapTileIntersectsViewport(x, y, tileWorld, width, height) {
  const left = state.map.offsetX + x * tileWorld * state.map.scale;
  const top = state.map.offsetY + y * tileWorld * state.map.scale;
  const size = tileWorld * state.map.scale;
  return left < width && left + size > 0
    && top < height && top + size > 0;
}

function scheduleMapTilesRender() {
  if (mapRenderFrame) return;
  mapRenderFrame = window.requestAnimationFrame(() => {
    mapRenderFrame = 0;
    renderTiles();
  });
}

function overviewLevel() {
  const levels = Array.isArray(state.data?.map?.levels) ? state.data.map.levels : [];
  return levels.reduce((largest, entry) => Math.max(largest, Number(entry.z) || 0), 0);
}

function updateMapOverlayVisibility() {
  // The overview remains a complete base while the next detail level is loading.
  const ready = state.map.overviewReady;
  els.regionLayer.style.visibility = ready ? "visible" : "hidden";
  els.zoneHighlightLayer.style.visibility = ready ? "visible" : "hidden";
}

function updateOverviewReadiness() {
  const expected = state.map.overviewExpected;
  const ready = expected > 0
    && state.map.overviewTiles.size === expected
    && [...state.map.overviewTiles.values()].every(image => image.dataset.loaded === "true");
  if (ready === state.map.overviewReady) return;
  state.map.overviewReady = ready;
  els.mapViewport.classList.toggle("has-map-coverage", ready);
  updateMapOverlayVisibility();
  if (ready) scheduleMapTilesRender();
}

function renderOverviewTiles() {
  if (!state.data?.map) return;
  const level = overviewLevel();
  const levelMeta = (state.data.map.levels || []).find(entry => Number(entry.z) === level);
  const width = Number(levelMeta?.width || Math.ceil(state.map.width / (state.map.tileSize * 2 ** level)));
  const height = Number(levelMeta?.height || Math.ceil(state.map.height / (state.map.tileSize * 2 ** level)));
  const tileWorld = state.map.tileSize * 2 ** level;
  state.map.overviewExpected = width * height;
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const key = `${level}/${x}_${y}`;
      ensureMapTile(
        state.map.overviewTiles,
        key,
        els.overviewLayer,
        "map-tile map-overview-tile",
        `/tile/${level}/${x}_${y}.webp`,
        x,
        y,
        tileWorld,
        1,
        "high",
        updateOverviewReadiness,
      );
    }
  }
  updateOverviewReadiness();
}

function zoneIntersectsTile(zone, x, y, tileWorld) {
  const bounds = zone?.bounds;
  if (!bounds) return true;
  const left = Number(bounds.left);
  const top = Number(bounds.top);
  const right = Number(bounds.right);
  const bottom = Number(bounds.bottom);
  if (![left, top, right, bottom].every(Number.isFinite)) return true;
  const tileLeft = x * tileWorld;
  const tileTop = y * tileWorld;
  return tileLeft < right && tileLeft + tileWorld > left && tileTop < bottom && tileTop + tileWorld > top;
}

function renderTiles(force = false) {
  if (!state.map.initialized) return;
  const {clientWidth: viewportWidth, clientHeight: viewportHeight} = els.mapViewport;
  const regionLayer = state.data?.fishingRegionLayer || {};
  const highlightConfig = regionLayer.highlight || {};
  const highlightedZones = mapHighlightZones();
  const regionsEnabled = Boolean(state.regionVisible && regionLayer.tileUrlTemplate);
  const highlightEnabled = Boolean(highlightedZones.length && highlightConfig.tileUrlTemplate);
  const highlightOpacity = state.mapFishItemId != null ? .52 : Math.min(finiteNumberOrNull(highlightConfig.defaultOpacity) ?? .38, .38);
  const geometry = [state.map.width, state.map.height, state.map.tileSize];
  const regionCoverage = prepareMapOverlayTiles(state.map.regionTiles, regionsEnabled
    ? JSON.stringify([regionLayer.revision, regionLayer.displayRevision, regionLayer.tileUrlTemplate, geometry]) : null);
  const highlightCoverage = prepareMapOverlayTiles(state.map.highlightTiles, highlightEnabled
    ? JSON.stringify([regionLayer.revision, highlightConfig.tileUrlTemplate, highlightedZones.map(zone => [zone.rgb, tableHighlightColor(zone)]), highlightOpacity, geometry]) : null);
  if (viewportWidth <= 0 || viewportHeight <= 0) return;
  renderOverviewTiles();
  const level = tileLevelForScale(state.map.scale);
  const overview = overviewLevel();
  els.mapViewport.classList.toggle("is-overview-scale", level === overview);
  const factor = 2 ** level;
  const tileWorld = state.map.tileSize * factor;
  const margin = tileWorld * (level === 0 ? .18 : level === 1 ? .42 : .72);
  const left = Math.max(0, -state.map.offsetX / state.map.scale - margin);
  const top = Math.max(0, -state.map.offsetY / state.map.scale - margin);
  const right = Math.min(state.map.width, (viewportWidth - state.map.offsetX) / state.map.scale + margin);
  const bottom = Math.min(state.map.height, (viewportHeight - state.map.offsetY) / state.map.scale + margin);
  const minX = Math.max(0, Math.floor(left / tileWorld));
  const minY = Math.max(0, Math.floor(top / tileWorld));
  const maxX = Math.min(Math.ceil(state.map.width / tileWorld) - 1, Math.floor(right / tileWorld));
  const maxY = Math.min(Math.ceil(state.map.height / tileWorld) - 1, Math.floor(bottom / tileWorld));
  const wanted = new Set();
  const wantedRegions = new Set();
  const wantedHighlights = new Set();
  const requiredRegions = new Set();
  const requiredHighlights = new Set();
  const visibleFrame = measureMapVisibleFrame();
  const viewportCenterX = (-state.map.offsetX + visibleFrame.centerX) / state.map.scale;
  const viewportCenterY = (-state.map.offsetY + visibleFrame.centerY) / state.map.scale;
  const coordinates = [];
  for (let x = minX; x <= maxX; x++) {
    for (let y = minY; y <= maxY; y++) coordinates.push({ x, y });
  }
  coordinates.sort((a, b) => {
    const aDistance = (a.x * tileWorld + tileWorld / 2 - viewportCenterX) ** 2 + (a.y * tileWorld + tileWorld / 2 - viewportCenterY) ** 2;
    const bDistance = (b.x * tileWorld + tileWorld / 2 - viewportCenterX) ** 2 + (b.y * tileWorld + tileWorld / 2 - viewportCenterY) ** 2;
    return aDistance - bDistance;
  });

  pruneMapTiles(state.map.fallbackTiles, new Set());
  state.map.tileLevel = level;
  if (level !== overview) {
    coordinates.forEach(({ x, y }, index) => {
      const key = `${level}/${x}_${y}`;
      wanted.add(key);
      ensureMapTile(
        state.map.tiles,
        key,
        els.tileLayer,
        "map-tile map-detail-tile",
        `/tile/${level}/${x}_${y}.webp`,
        x,
        y,
        tileWorld,
        1,
        index < 4 ? "high" : "auto",
        scheduleMapTilesRender,
      );
      const image = state.map.tiles.get(key);
      if (image) image.style.zIndex = "2";
    });
  }
  for (const image of state.map.tiles.values()) {
    image.style.zIndex = Number(image.dataset.level) === level ? "2" : "1";
  }
  const baseReady = level === overview
    ? state.map.overviewReady
    : wanted.size > 0 && [...wanted].every(key => state.map.tiles.get(key)?.dataset.loaded === "true");
  state.map.detailBaseReady = baseReady;
  if (baseReady) {
    pruneMapTiles(state.map.tiles, wanted);
    state.map.displayedLevel = level;
  }

  if (regionsEnabled) {
    for (const { x, y } of coordinates) {
      const key = `${regionLayer.displayRevision || regionLayer.revision || "unversioned"}/${level}/${x}_${y}`;
      wantedRegions.add(key);
      if (mapTileIntersectsViewport(x, y, tileWorld, viewportWidth, viewportHeight)) requiredRegions.add(key);
      ensureMapTile(
        state.map.regionTiles,
        key,
        els.regionLayer,
        "map-overlay-tile fishing-region-tile",
        mapLayerTileUrl(regionLayer.tileUrlTemplate, level, x, y),
        x,
        y,
        tileWorld,
        1,
        "low",
        ready => { if (ready) scheduleMapTilesRender(); },
        true,
      );
      const image = state.map.regionTiles.get(key);
      if (image) image.dataset.overlayLevel = String(level);
    }
  }
  if (highlightEnabled) {
    for (const highlightedZone of highlightedZones) {
    const highlightedRgb = Number(highlightedZone.rgb);
    const highlightedColor = tableHighlightColor(highlightedZone);
    for (const { x, y } of coordinates) {
      if (!zoneIntersectsTile(highlightedZone, x, y, tileWorld)) continue;
      const key = `${level}/${x}_${y}`;
      const highlightKey = `${regionLayer.revision || "unversioned"}/${highlightedRgb}/${highlightedColor}/${key}`;
      wantedHighlights.add(highlightKey);
      if (mapTileIntersectsViewport(x, y, tileWorld, viewportWidth, viewportHeight)) requiredHighlights.add(highlightKey);
      ensureMapTile(
        state.map.highlightTiles,
        highlightKey,
        els.zoneHighlightLayer,
        "map-overlay-tile fishing-region-highlight-tile",
        mapLayerTileUrl(highlightConfig.tileUrlTemplate, level, x, y, highlightedRgb, highlightedColor),
        x,
        y,
        tileWorld,
        highlightOpacity,
        "low",
        ready => { if (ready) scheduleMapTilesRender(); },
        true,
      );
      const image = state.map.highlightTiles.get(highlightKey);
      if (image) image.dataset.overlayLevel = String(level);
    }
    }
  }
  commitMapOverlayTiles(state.map.regionTiles, regionCoverage, level, wantedRegions, requiredRegions);
  commitMapOverlayTiles(state.map.highlightTiles, highlightCoverage, level, wantedHighlights, requiredHighlights);
  state.map.tileLevel = level;
  updateMapOverlayVisibility();
  if (force) {
    renderSpotPoints(state.filteredZones);
    renderSettlementMarkers();
  }
}

function handleMapLootIconError(event) {
  const image = event.target;
  if (image?.tagName !== "IMG" || !image.matches(".loot-icon img")) return;
  const holder = image.closest(".loot-icon");
  if (!holder || !els.spotDrawer.contains(holder)) return;
  image.classList.add("is-hidden");
  holder.classList.add("is-missing");
  holder.setAttribute("role", "img");
  holder.setAttribute("aria-label", "Icon unavailable");
}

function bindMap() {
  els.spotDrawer.addEventListener("error", handleMapLootIconError, true);
  const applyPendingMapDrag = () => {
    mapPanFrame = 0;
    const drag = state.map.drag;
    if (!drag || drag.lastX == null || drag.lastY == null) return;
    state.map.offsetX = drag.offsetX + drag.lastX - drag.startX;
    state.map.offsetY = drag.offsetY + drag.lastY - drag.startY;
    clampMap();
    applyMapTransform();
    scheduleMapTilesRender();
  };
  els.mapViewport.addEventListener("wheel", event => {
    event.preventDefault();
    const rect = els.mapViewport.getBoundingClientRect();
    const factor = Math.exp(Math.max(-180, Math.min(180, -event.deltaY)) * .0018);
    if (!pendingMapWheel) pendingMapWheel = { factor: 1, anchorX: 0, anchorY: 0 };
    pendingMapWheel.factor *= factor;
    pendingMapWheel.anchorX = event.clientX - rect.left;
    pendingMapWheel.anchorY = event.clientY - rect.top;
    if (!mapWheelFrame) mapWheelFrame = window.requestAnimationFrame(() => {
      mapWheelFrame = 0;
      const pending = pendingMapWheel;
      pendingMapWheel = null;
      if (pending) zoomMap(pending.factor, pending.anchorX, pending.anchorY);
    });
  }, { passive: false });

  els.mapViewport.addEventListener("pointerdown", event => {
    if (event.button !== 0) return;
    els.mapViewport.setPointerCapture(event.pointerId);
    state.map.drag = { id: event.pointerId, startX: event.clientX, startY: event.clientY, lastX: event.clientX, lastY: event.clientY, offsetX: state.map.offsetX, offsetY: state.map.offsetY, moved: false };
    els.mapViewport.classList.add("is-dragging");
  });
  els.mapViewport.addEventListener("pointermove", event => {
    const drag = state.map.drag;
    if (!drag || drag.id !== event.pointerId) return;
    const dx = event.clientX - drag.startX;
    const dy = event.clientY - drag.startY;
    if (Math.hypot(dx,dy) > 4) drag.moved = true;
    drag.lastX = event.clientX;
    drag.lastY = event.clientY;
    if (!mapPanFrame) mapPanFrame = window.requestAnimationFrame(applyPendingMapDrag);
  });
  const endPointer = event => {
    const drag = state.map.drag;
    if (!drag || drag.id !== event.pointerId) return;
    drag.lastX = event.clientX;
    drag.lastY = event.clientY;
    if (mapPanFrame) window.cancelAnimationFrame(mapPanFrame);
    applyPendingMapDrag();
    state.map.drag = null;
    els.mapViewport.classList.remove("is-dragging");
    if (!drag.moved) inspectMapPoint(event.clientX, event.clientY);
    else renderTiles(true);
  };
  els.mapViewport.addEventListener("pointerup", endPointer);
  els.mapViewport.addEventListener("pointercancel", event => { if (state.map.drag?.id === event.pointerId) { if (mapPanFrame) window.cancelAnimationFrame(mapPanFrame); mapPanFrame = 0; state.map.drag = null; els.mapViewport.classList.remove("is-dragging"); } });
  els.mapViewport.addEventListener("keydown", event => {
    const step = event.shiftKey ? 180 : 70;
    if (["ArrowLeft","ArrowRight","ArrowUp","ArrowDown"].includes(event.key)) {
      event.preventDefault();
      if (event.key === "ArrowLeft") state.map.offsetX += step;
      if (event.key === "ArrowRight") state.map.offsetX -= step;
      if (event.key === "ArrowUp") state.map.offsetY += step;
      if (event.key === "ArrowDown") state.map.offsetY -= step;
      clampMap(); applyMapTransform(); renderTiles();
    }
    if (event.key === "+" || event.key === "=") zoomMap(1.24);
    if (event.key === "-") zoomMap(1 / 1.24);
  });
  els.zoomIn.addEventListener("click", () => zoomMap(1.3));
  els.zoomOut.addEventListener("click", () => zoomMap(1 / 1.3));
  els.zoomHome.addEventListener("click", homeMap);
  renderMapVisibleFrame();
  let resizeFrame = 0;
  const resizeMap = () => {
    resizeFrame = 0;
    const previousFrame = state.map.visibleFrame || measureMapVisibleFrame();
    const nextFrame = renderMapVisibleFrame();
    if (!nextFrame.width || !nextFrame.height) return;
    if (state.map.initialized) {
      state.map.offsetX += nextFrame.centerX - previousFrame.centerX;
      state.map.offsetY += nextFrame.centerY - previousFrame.centerY;
      state.map.minScale = Math.max(.01, Math.min(nextFrame.width / state.map.width, nextFrame.height / state.map.height) * .95);
      clampMap(nextFrame); applyMapTransform(); renderTiles(true);
    }
  };
  const scheduleResize = () => { if (!resizeFrame) resizeFrame = window.requestAnimationFrame(resizeMap); };
  if (typeof ResizeObserver === "function") {
    const observer = new ResizeObserver(scheduleResize);
    observer.observe(els.mapViewport);
    if (els.mapTools) observer.observe(els.mapTools);
    if (els.spotDrawer) observer.observe(els.spotDrawer);
  }
  window.addEventListener("resize", scheduleResize);
}

function selectZone(zone, point = undefined) {
  const fish = selectedMapFish();
  if (fish && zone && !fish.areas.some(area => area.rgb === zone.rgb)) {
    state.mapFishItemId = null;
    updateOpenMapFishCard();
  }
  state.hoveredZone = null;
  state.selectedZone = zone || null;
  state.selectedPoint = zone
    ? (point && Number.isFinite(Number(point.x)) && Number.isFinite(Number(point.y))
      ? { ...point, x: Number(point.x), y: Number(point.y) }
      : null)
    : null;
  if (state.selectedPoint) showPin(state.selectedPoint.x, state.selectedPoint.y, state.selectedPoint.sourceKind === "ranking");
  else els.mapPin.classList.add("is-hidden");
  updateMapResultSelection();
  renderTiles(true);
}

function renderEmptySpotDrawer() {
  els.spotDrawer.innerHTML = `<div class="drawer-empty"><strong>Choose a fishing spot</strong></div>`;
}

function closeSpotDrawer() {
  window.BslGamePins?.close();
  setSpotDrawerOpen(false);
  state.spotRequestId += 1;
  state.selectedZone = null;
  state.selectedPoint = null;
  state.hoveredZone = null;
  els.mapPin.classList.add("is-hidden");
  renderEmptySpotDrawer();
  updateMapResultSelection();
  renderTiles(true);
}

async function resolveFishingMapPoint(x, y) {
  const result = await request(`/api/zone-at?x=${x}&y=${y}`);
  const exact = state.zoneByRgb.get(normalizeRgb(result.rgb ?? result.zone?.rgb));
  if (exact && inferZoneRole(exact) === "named-table") return result;
  const tolerance = Math.min(12, Math.max(4, 12 / state.map.scale));
  const nearby = state.zones.filter(zone => usableFishingZone(zone)
    && inferZoneRole(zone) === "named-table" && zone.center
    && Math.hypot(zone.center.x - x, zone.center.y - y) <= tolerance)
    .sort((a,b) => Math.hypot(a.center.x - x, a.center.y - y) - Math.hypot(b.center.x - x, b.center.y - y));
  for (const candidate of nearby) {
    const point = {x:Math.floor(candidate.center.x), y:Math.floor(candidate.center.y)};
    const resolved = await request(`/api/zone-at?x=${point.x}&y=${point.y}`);
    if (normalizeRgb(resolved.rgb ?? resolved.zone?.rgb) === candidate.rgb) {
      return {...resolved, coordinate:point, nearby:true};
    }
  }
  return result;
}


async function inspectMapPoint(clientX, clientY) {
  const rect = els.mapViewport.getBoundingClientRect();
  const x = Math.floor((clientX - rect.left - state.map.offsetX) / state.map.scale);
  const y = Math.floor((clientY - rect.top - state.map.offsetY) / state.map.scale);
  if (x < 0 || y < 0 || x >= state.map.width || y >= state.map.height) return;
  const pending = state.pendingMapLocation;
  const requestId = ++state.mapPointRequestId;
  showPin(x, y);
  if (!pending) {
    setSpotDrawerOpen(true);
    els.spotDrawer.innerHTML = `<div class="loot-loading"><span class="spinner"></span><span>Resolving exact fishing table…</span></div>`;
  }
  try {
    const result = await resolveFishingMapPoint(x, y);
    if (requestId !== state.mapPointRequestId || pending !== state.pendingMapLocation
      || !document.getElementById("page-map").classList.contains("is-active")) return;
    const rgb = normalizeRgb(result.rgb ?? result.zone?.rgb ?? result.zoneRgb);
    const knownZone = state.zoneByRgb.get(rgb) || result.zone || null;
    const zone = knownZone || { rgb, name: result.name || rgbToText(rgb), center: { x, y }, active: true, dataKnown: false };
    if (pending) {
      if (!usableFishingZone(knownZone)) {
        showToast("Choose a point inside a mapped fishing table.", true);
        return;
      }
      const marker = pending.node?.pixel;
      if (knownZone.zoneRole === "broad-default" && marker
        && Math.abs(x - marker.x) <= 1 && Math.abs(y - marker.y) <= 1) {
        showToast("Click the water beside the landmark.", true);
        return;
      }
      acceptFishingLocation(zone, result.coordinate || {x,y}, result.location, pending);
      if (result.nearby) showToast(`Selected nearby ${zone.name}.`);
      return;
    }

    selectZone(zone, { ...(result.coordinate || {x,y}), location: result.location, exactFishingPoint: usableFishingZone(knownZone) });
    await loadSpotDetails(rgb);
  } catch (error) {
    if (requestId !== state.mapPointRequestId || pending !== state.pendingMapLocation
      || !document.getElementById("page-map").classList.contains("is-active")) return;
    if (pending) showToast(error.message, true);
    else renderDrawerError(error.message);
  }
}

function acceptFishingLocation(zone, point, inferredLocation, pending = null) {
  if (pending) {
    state.pendingMapLocation = null;
    els.captureMapPrompt.classList.add("is-hidden");
  }
  const namedSpot = inferZoneRole(zone) === "named-table";
  const node = namedSpot ? null : pending?.node || null;
  const name = namedSpot ? zone.name : pending?.locationName || inferredLocation?.name || zone.name;
  const inputValue = namedSpot ? name : pending?.inputValue || name;
  const location = {
    type: node ? "node" : (point ? "map" : "zone"),
    inputKey: captureInputKey(inputValue),
    inputValue,
    locationName: name,
    node,
    zone: { ...zone, depth: zone.depth || depthKey(zone) },
    point,
    requiresExactClick: false,
    anchor: pending?.anchor,
    inferredLocation: node ? null : inferredLocation,
    source: point ? "map-click" : "fishing-region",
  };
  if (pending?.scope === "stats") {
    commitStatsLocation(location);
    navigate("stats");
  } else {
    els.haulSpot.value = inputValue;
    commitCaptureLocation(location);
    navigate("capture");
  }
  showToast(`${name} selected`);
}

function mapLocationAction(zone) {
  if (!state.pendingMapLocation) return "";
  const point = state.selectedPoint;
  if (!usableFishingZone(zone) || (point ? !point.exactFishingPoint : zone.zoneRole !== "named-table")) return "";
  const label = state.pendingMapLocation?.scope === "stats" ? "Use for statistics" : "Use for haul";
  return `<button type="button" class="location-map-action drawer-use-location">${locationSuggestionIcon()}${label}</button>`;
}

function bindMapLocationAction(zone) {
  $(".drawer-use-location", els.spotDrawer)?.addEventListener("click", () => {
    if (state.selectedZone?.rgb !== zone?.rgb) return;
    const selected = state.selectedPoint;
    const point = selected ? { x: selected.x, y: selected.y } : null;
    const pending = state.pendingMapLocation;
    // A table chosen from the map list has no exact point or landmark association.
    acceptFishingLocation(zone, point, selected?.location, pending && { scope: pending.scope });
  });
}

function showPin(x, y, approximate = false) {
  els.mapPin.dataset.mapWorldX = String(x);
  els.mapPin.dataset.mapWorldY = String(y);
  els.mapPin.style.left = `${state.map.offsetX + x * state.map.scale}px`;
  els.mapPin.style.top = `${state.map.offsetY + y * state.map.scale}px`;
  els.mapPin.classList.toggle("is-approximate", approximate);
  els.mapPin.classList.remove("is-hidden");
}

function focusZone(zone, {fitBounds = false} = {}) {
  const focusPoint = zone?.center;
  if (!focusPoint) { showToast("This table has no mapped area yet.", true); return; }
  if (fitBounds) {
    // Fit once in the final drawer layout instead of requesting an intermediate zoom.
    els.spotDrawer.classList.remove("is-closed");
    renderMapVisibleFrame();
  }
  const frame = measureMapVisibleFrame();
  const bounds = fitBounds && zone.bounds;
  if (bounds) {
    // Preserve the old final detail level without fetching its intermediate zoom.
    state.map.tileLevel = tileLevelForScale(Math.min(Math.max(state.map.scale, .50), state.map.maxScale));
  }
  const targetScale = bounds
    ? Math.min(2, Math.max(.25, Math.min(frame.width / (bounds.right-bounds.left+240), frame.height / (bounds.bottom-bounds.top+240))))
    : Math.max(state.map.scale, .50);
  state.map.scale = Math.min(targetScale, state.map.maxScale);
  state.map.offsetX = frame.centerX - focusPoint.x * state.map.scale;
  state.map.offsetY = frame.centerY - focusPoint.y * state.map.scale;
  clampMap(); applyMapTransform();
  selectZone(zone, null);
  setSpotDrawerOpen(true);
  loadSpotDetails(zone.rgb);
}

function focusEvidenceCluster(zone, point) {
  if (!zone || !point) return;
  const frame = measureMapVisibleFrame();
  state.map.scale = Math.min(Math.max(state.map.scale, .50), state.map.maxScale);
  state.map.offsetX = frame.centerX - Number(point.x) * state.map.scale;
  state.map.offsetY = frame.centerY - Number(point.y) * state.map.scale;
  clampMap();
  applyMapTransform();
  selectZone(zone, point);
  setSpotDrawerOpen(true);
  loadSpotDetails(zone.rgb);
}

async function loadSpotDetails(rgb) {
  const keepGamePins = window.BslGamePins?.hasOpenControlsFor(rgb);
  if (!keepGamePins) window.BslGamePins?.close();
  const requestId = ++state.spotRequestId;
  const zone = state.zoneByRgb.get(Number(rgb)) || state.selectedZone || { rgb: Number(rgb), name: rgbToText(rgb) };
  if (state.selectedZone?.rgb !== zone.rgb) selectZone(zone);
  setSpotDrawerOpen(true);
  if (!keepGamePins) {
    els.spotDrawer.innerHTML = `<div class="loot-loading"><span class="spinner"></span><span>Loading ${escapeHtml(zone.name)}…</span></div>${mapLocationAction(zone)}`;
    bindMapLocationAction(zone);
  }
  try {
    const detail = await request(`/api/zone/${Number(rgb)}?method=${encodeURIComponent(state.method.map)}`);
    if (requestId !== state.spotRequestId) return;
    renderSpotDrawer(zone, detail);
  } catch (error) {
    if (requestId !== state.spotRequestId) return;
    if (keepGamePins) { showToast("Could not refresh this fishing table.", true); return; }
    renderDrawerError(error.message, zone);
  }
}

function renderDrawerError(message, zone = state.selectedZone) {
  window.BslGamePins?.close();
  els.spotDrawer.innerHTML = `<button type="button" class="drawer-close" aria-label="Close fishing table" style="position:absolute;right:14px;top:14px;z-index:3">×</button><div class="drawer-empty"><div class="empty-pin"><span></span></div><strong>${escapeHtml(zone?.name || "Fishing table unavailable")}</strong><p>${escapeHtml(message || "No verified loot table is available for this point.")}</p>${mapLocationAction(zone)}</div>`;
  $(".drawer-close", els.spotDrawer).addEventListener("click", closeSpotDrawer);
  bindMapLocationAction(zone);
}

function knownRate(row) {
  const normalized = row.normalizedDropRateText ?? row.normalized_rate_text ?? row.rateText;
  const stateName = String(row.normalizedDropRateState ?? row.rateState ?? "").toLowerCase();
  if (stateName && stateName !== "known") return null;
  if (normalized == null || normalized === "" || /^(?:\?|unknown|unavailable)$/i.test(String(normalized).trim())) return null;
  return String(normalized).includes("%") ? String(normalized) : `${normalized}%`;
}

function renderSpotDrawer(zone, detail) {
  const method = state.method.map;
  const methodLabel = method === "rod" ? "Fishing" : "Harpooning";
  const methodIcon = method === "rod" ? 16141 : 16154;
  if (detail.available === false) {
    renderDrawerError(detail.note || detail.dataQualityNote || "This point is mapped, but its loot table is not known yet.", zone);
    return;
  }
  const allRows = Array.isArray(detail.speciesRows) ? detail.speciesRows : Array.isArray(detail.items) ? detail.items : [];
  const rows = allRows.filter(row => {
    const methods = row.catchMethods || row.methods || (row.catchMethod ? [row.catchMethod] : []);
    const pool = String(row.groupLabel || row.group || "").trim().toLowerCase();
    const assignedToTable = pool && pool !== "unassigned";
    return assignedToTable && (!methods.length || methods.includes(method));
  });
  const uniqueRows = deduplicateTableRows(rows);
  if (detail.profileLabel?.startsWith("calculator-")) {
    for (const row of uniqueRows) {
      row.catchEstimate = defaultCatchEstimate(row, detail.groups || [], method);
    }
  }
  const gradeSections = groupTableRowsByGrade(uniqueRows);
  const selectedEvidence = state.selectedPoint?.sourceKind === "ranking" ? state.selectedPoint : null;
  const observedRows = Array.isArray(selectedEvidence?.observedFish) ? selectedEvidence.observedFish : [];

  const title = detail.zoneName || zone.name;
  window.BslGamePins?.beforeRender(zone);
  els.spotDrawer.innerHTML = `
    <div class="drawer-header">
      <div class="drawer-title-row">
        <h2>${escapeHtml(title)}</h2>
        ${window.BslGamePins?.header(zone) || ""}
        <button type="button" class="drawer-close" aria-label="Close fishing table">×</button>
      </div>
      ${mapLocationAction(zone)}
    </div>
    <div class="loot-content">
      ${observedRows.length ? `<details class="evidence-section drawer-leaderboard-details">
        <summary>Leaderboard records</summary>
        <div class="loot-grid observed-grid">${observedRows.map(row => {
          const itemId = Number(row.itemId ?? row.id);
          const priceRaw = Number(row.priceRaw ?? row.price ?? 0);
          return `<div class="loot-item observed-item">
            <div class="loot-icon grade-frame ${itemGradeClass(row.grade || row.iconGradeTone)}"><img src="/icon/${itemId}.webp" alt=""></div>
            <div class="loot-meta"><strong>${escapeHtml(row.label || row.name || itemId)}</strong><small class="loot-value">${priceRaw > 0 ? `${silver(priceRaw)} silver` : "Value unknown"}</small></div>
            <span class="observation-count" aria-label="${number(row.observations || 0)} leaderboard records">×${number(row.observations || 0)}</span>
          </div>`;
        }).join("")}</div>
      </details>` : ""}
      ${gradeSections.length ? gradeSections.map(renderTableLootSection).join("") : `<div class="empty-state compact"><strong>No verified ${methodLabel.toLowerCase()} items</strong></div>`}
    </div>`;
  els.spotDrawer.scrollTop = 0;
  const closeButton = $(".drawer-close", els.spotDrawer);
  if (closeButton) closeButton.addEventListener("click", closeSpotDrawer);
  window.BslGamePins?.bindDrawer(zone);
  bindMapLocationAction(zone);
}

function gradeClass(label) {
  return String(label || "").toLowerCase().replace(/[^a-z]+/g, "-").replace(/^-|-$/g, "");
}

function itemGradeClass(grade) {
  const key = String(grade || "").toLowerCase().replace(/[^a-z0-9]+/g, "");
  if (["prize", "red", "orange", "grade4", "4"].includes(key)) return "grade-prize";
  if (["rare", "yellow", "grade3", "3"].includes(key)) return "grade-rare";
  if (["highquality", "blue", "grade2", "2"].includes(key)) return "grade-high-quality";
  if (["general", "green", "grade1", "1"].includes(key)) return "grade-general";
  return "grade-unknown";
}

function deduplicateTableRows(rows) {
  const byItem = new Map();
  rows.forEach(row => {
    const itemId = Number(row.itemId ?? row.id);
    if (!Number.isFinite(itemId)) return;
    const pool = String(row.groupLabel || row.group || "Unassigned").trim() || "Unassigned";
    const condition = String(row.conditionText || "").trim();
    const conditional = Boolean(row.hasConditions || row.conditionId || condition);
    const sourceEntry = {
      pool,
      rate: knownRate(row),
      state: conditional ? "conditional" : String(row.normalizedDropRateState || row.rateState || (knownRate(row) ? "known" : "unknown")).toLowerCase(),
      condition,
      conditionId: row.conditionId ?? null,
    };
    const existing = byItem.get(itemId);
    if (!existing) {
      byItem.set(itemId, {
        ...row,
        itemId,
        sourcePools: [pool],
        sourceRates: knownRate(row) ? [knownRate(row)] : [],
        sourceConditions: row.conditionText ? [row.conditionText] : [],
        sourceEntries: [sourceEntry],
      });
      return;
    }
    if (!existing.sourcePools.includes(pool)) existing.sourcePools.push(pool);
    const rate = knownRate(row);
    if (rate && !existing.sourceRates.includes(rate)) existing.sourceRates.push(rate);
    if (row.conditionText && !existing.sourceConditions.includes(row.conditionText)) existing.sourceConditions.push(row.conditionText);
    if (!existing.sourceEntries.some(entry => entry.pool === sourceEntry.pool && entry.rate === sourceEntry.rate && entry.state === sourceEntry.state && entry.condition === sourceEntry.condition && entry.conditionId === sourceEntry.conditionId)) existing.sourceEntries.push(sourceEntry);
    if (!existing.grade && row.grade) existing.grade = row.grade;
    if (!existing.iconGradeTone && row.iconGradeTone) existing.iconGradeTone = row.iconGradeTone;
  });
  return [...byItem.values()];
}

function gradeSectionForRow(row) {
  if (row.isFish === false) return { key: "other", label: "Other loot", order: 5, badge: "other" };
  const frame = itemGradeClass(row.grade || row.iconGradeTone || row.icon_grade_tone);
  if (frame === "grade-prize") return { key: "prize", label: "Red fish", order: 0, badge: "prize" };
  if (frame === "grade-rare") return { key: "rare", label: "Yellow fish", order: 1, badge: "rare" };
  if (frame === "grade-high-quality") return { key: "high-quality", label: "Blue fish", order: 2, badge: "high-quality" };
  if (frame === "grade-general") return { key: "general", label: "Green fish", order: 3, badge: "general" };
  return { key: "unknown", label: "Other fish", order: 4, badge: "other" };
}

function groupTableRowsByGrade(rows) {
  const sections = new Map();
  rows.forEach(row => {
    const definition = gradeSectionForRow(row);
    if (!sections.has(definition.key)) sections.set(definition.key, { ...definition, rows: [] });
    sections.get(definition.key).rows.push(row);
  });
  return [...sections.values()]
    .sort((a,b) => a.order - b.order)
    .map(section => ({ ...section, rows: section.rows.sort((a,b) => String(a.label || a.name).localeCompare(String(b.label || b.name))) }));
}

function renderObservedEvidence(point) {
  const rows = Array.isArray(point.observedFish) ? point.observedFish : [];
  const observations = Number(point.observations || 0);
  const radius = Number(point.uncertaintyGameUnits || 500);
  return `<section class="evidence-section">
    <div class="evidence-heading"><div><h3>Evidence near this position</h3><p>Grouped nearby rankings · each position has ${number(radius)}-unit uncertainty · capture method is not recorded · not a catch rate</p></div><span>${number(observations)} observations</span></div>
    <div class="loot-grid observed-grid">${rows.map(row => {
      const itemId = Number(row.itemId ?? row.id);
      const priceRaw = Number(row.priceRaw ?? row.price ?? 0);
      return `<div class="loot-item observed-item">
        <div class="loot-icon grade-frame ${itemGradeClass(row.grade || row.iconGradeTone)}"><img src="/icon/${itemId}.webp" alt=""></div>
        <div class="loot-meta"><strong>${escapeHtml(row.label || row.name || itemId)}</strong><small class="loot-value">${priceRaw > 0 ? `${silver(priceRaw)} silver` : "Value unknown"}</small></div>
        <span class="observation-count">×${number(row.observations || 0)}</span>
      </div>`;
    }).join("")}</div>
  </section>`;
}

function renderTableLootSection(section) {
  return `<section class="loot-section">
    <div class="loot-heading"><span class="grade-badge ${section.badge}">${escapeHtml(section.label)}</span><small>${section.rows.length}</small></div>
    <div class="loot-grid">${section.rows.map(row => {
      const itemId = Number(row.itemId ?? row.id);
      const priceRaw = Number(row.priceRaw ?? row.price ?? 0);
      return `<div class="loot-item">
        <div class="loot-icon grade-frame ${itemGradeClass(row.grade || row.iconGradeTone || row.icon_grade_tone)}"><img src="/icon/${itemId}.webp" alt=""></div>
        <div class="loot-meta"><strong>${escapeHtml(row.label || row.name || itemId)}</strong><div class="loot-facts"><small class="loot-value">${priceRaw > 0 ? `${silver(priceRaw)} silver` : "Value unknown"}</small>${renderTableRowRate(row)}</div></div>
      </div>`;
    }).join("")}</div>
  </section>`;
}

function defaultCatchEstimate(row, groups, method) {
  if (row.isFish !== true || row.sourceEntries?.length !== 1) return null;
  const [entry] = row.sourceEntries;
  if (entry.state !== "known" || entry.condition || !row.catchMethods?.includes(method)) return null;
  const matches = groups.filter(group => group.label === entry.pool && group.catchMethods?.includes(method));
  if (matches.length !== 1) return null;
  const [group] = matches;
  if (group.normalizedDropRateState !== "known" || group.conditionText || group.conditionOptions?.length) return null;
  const percent = text => typeof text === "string" && /^\d+(?:\.\d+)?%$/.test(text) ? Number.parseFloat(text) : NaN;
  const poolRate = percent(group.normalizedDropRateText);
  const fishRate = percent(entry.rate);
  if (!(poolRate > 0 && poolRate <= 100 && fishRate > 0 && fishRate <= 100)) return null;
  const chance = poolRate * fishRate / 100;
  return chance < 0.01 ? "<0.01%" : `${Number(chance.toFixed(2))}%`;
}

function renderTableRowRate(row) {
  const entries = row.sourceEntries || [{
    pool: String(row.groupLabel || row.group || "Unknown"),
    rate: knownRate(row),
    state: row.hasConditions || row.conditionId || row.conditionText ? "conditional" : "unknown",
    condition: String(row.conditionText || ""),
  }];
  const conditional = entries.some(entry => entry.state === "conditional");
  const single = entries.length === 1 && !conditional;
  const label = single ? entries[0].rate || "Unknown" : conditional ? "Conditional" : "Rates";
  const itemName = String(row.label || row.name || row.itemId);
  return `<details class="loot-rate-details${single && entries[0].rate ? " has-rate" : ""}">
    <summary class="${single && entries[0].rate ? "item-rate" : "pool-count"}" aria-label="${escapeHtml(`${itemName}: ${label}. Source percentages`)}">${escapeHtml(label)}</summary>
    <div class="loot-rate-options">${entries.map(entry => `<div class="loot-rate-option"><strong>${escapeHtml(entry.pool)}</strong><span>${escapeHtml(entry.rate || "Unknown")}</span>${entry.condition ? `<small>${escapeHtml(entry.condition)}</small>` : entry.state === "conditional" ? `<small>Source condition is not specified.</small>` : ""}</div>`).join("")}
      ${row.catchEstimate ? `<div class="loot-rate-option"><strong>Per catch</strong><span>≈ ${escapeHtml(row.catchEstimate)}</span></div><small>Default fishing setup.</small>` : "<small>Within each source pool, not per-cast odds.</small>"}
    </div>
  </details>`;
}

function renderPoolSummary(groups, profileLabel = "") {
  if (String(profileLabel).startsWith("calculator-")) {
    return `<section class="pool-summary"><strong>Personal catch chances not calculated</strong><p class="table-accuracy-note">The source's pool percentages use a calculator profile whose inputs are not supplied here. They are not verified for your mastery or equipment. Fish-row percentages are source-model/community estimates within their pool, not verified per-cast probabilities.</p></section>`;
  }
  const poolPresentation = label => {
    const rawLabel = String(label || "Other").trim();
    const key = rawLabel.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
    const knownPools = {
      prize: { label: "Prize pool", className: "prize" },
      rare: { label: "Rare pool", className: "rare" },
      "high-quality": { label: "High Quality pool", className: "high-quality" },
      highquality: { label: "High Quality pool", className: "high-quality" },
      general: { label: "General pool", className: "general" },
      trash: { label: "Other loot", className: "trash" },
      harpoon: { label: "Harpoon pool", className: "harpoon" },
    };
    return knownPools[key] || { label: `${rawLabel} pool`, className: "other" };
  };
  const known = groups.map(group => {
    const presentation = poolPresentation(group.label || group.groupLabel || "Other");
    return { ...presentation, rate: knownRate(group) };
  }).filter(entry => entry.rate);
  if (!known.length) return "";
  return `<section class="pool-summary">
    <div class="pool-summary-heading"><strong>Source loot-pool rates</strong></div><p class="table-accuracy-note">Pools are separate from icon grades. Rates depend on conditions and are not individual fish catch chances.</p>
    ${known.map(entry => {
      const numericRate = Number.parseFloat(entry.rate);
      const width = Number.isFinite(numericRate) ? Math.max(0, Math.min(100,numericRate)) : 0;
      return `<div class="pool-summary-row ${escapeHtml(entry.className)}"><span>${escapeHtml(entry.label)}</span><div class="rate-track"><i style="width:${width}%"></i></div><strong>${escapeHtml(entry.rate)}</strong></div>`;
    }).join("")}
  </section>`;
}

function resultPoolRate(zone, method, label) {
  const byMethod = zone?.groupRatesByMethod || zone?.group_rates_by_method || {};
  const methodRates = byMethod?.[method] || {};
  const wanted = String(label).toLowerCase();
  const entry = Object.entries(methodRates).find(([key]) => String(key).toLowerCase() === wanted);
  if (!entry) return null;
  const value = typeof entry[1] === "object"
    ? entry[1]?.ratePercent ?? entry[1]?.rate ?? entry[1]?.value
    : entry[1];
  return finiteNumberOrNull(value);
}

function renderResultPoolRates(zone, method) {
  if (String(zone?.rateProfileLabel || "").startsWith("calculator-")) return "";
  const labels = method === "harpoon" ? ["Harpoon"] : ["Prize", "Rare"];
  const rates = labels
    .map(label => ({ label, rate: resultPoolRate(zone, method, label) }))
    .filter(entry => entry.rate != null);
  if (!rates.length) return "";
  return `<span class="result-pool-rates" aria-description="Loot-pool chance; this is separate from the fish icon grade">
    ${rates.map(entry => `<span class="result-pool-rate ${entry.label.toLowerCase()}"><span>${escapeHtml(entry.label)}</span><i><b style="width:${Math.max(1, Math.min(100, entry.rate))}%"></b></i><strong>${number(entry.rate, 2)}%</strong></span>`).join("")}
  </span>`;
}

function depthLabel(value) {
  const key = String(value || "open-sea");
  if (key === "inland") return "Inland fishing";
  if (key === "coast") return "Coastal fishing";
  if (key === "open-sea") return "Open sea";
  if (key.startsWith("depth-")) return `Depth ${key.slice(-1)}`;
  return key.replace(/-/g," ");
}

function zoneMatchesMethod(zone, method) {
  if (!zone.dataKnown) return true;
  return !zone.methods?.length || zone.methods.includes(method);
}

function itemMatchesMethod(item, method) {
  const methods = item.catchMethods || item.methods || (item.catchMethod ? [item.catchMethod] : item.method ? [item.method] : []);
  return !methods.length || methods.map(value => String(value).toLowerCase()).includes(method);
}

function zoneItemsForMethod(zone, method) {
  return (zone.items || []).filter(item => itemMatchesMethod(item, method));
}

function highestListedFishValue(zone, method) {
  let highest = null;
  for (const item of zoneItemsForMethod(zone, method)) {
    const isFish = item.isFish === true || (item.isFish !== false
      && state.fish.some(fish => Number(fish.itemId ?? fish.id) === Number(item.itemId ?? item.id)));
    if (!isFish) continue;
    const price = finiteNumberOrNull(item.priceRaw ?? item.price);
    if (price != null && price > 0) highest = highest == null ? price : Math.max(highest, price);
  }
  return highest;
}

function compareListedFishValue(a, b, method) {
  const aValue = highestListedFishValue(a, method);
  const bValue = highestListedFishValue(b, method);
  if (aValue == null && bValue == null) return 0;
  if (aValue == null) return 1;
  if (bValue == null) return -1;
  return bValue - aValue;
}

function experimentalMoneyMetric(zone, method) {
  const byMethod = zone?.experimentalMoneyByMethod;
  const source = byMethod?.[method];
  if (!source || String(source.status || "").toLowerCase() !== "modeled") return null;
  const consistentBaseFishValuePer100 = finiteNumberOrNull(source.consistentBaseFishValuePer100);
  if (consistentBaseFishValuePer100 == null) return null;
  return {
    consistentBaseFishValuePer100,
    expectedBaseFishValuePer100: finiteNumberOrNull(source.expectedBaseFishValuePer100),
    redFishChancePercent: finiteNumberOrNull(source.redFishChancePercent),
    consistencyPercentile: finiteNumberOrNull(source.consistencyPercentile),
    approximationErrorSilver: finiteNumberOrNull(source.approximationErrorSilver),
    quantileMethod: String(source.quantileMethod || "").trim(),
    rateProfileLabel: String(source.rateProfileLabel || "").trim(),
    sourceProfileConditions: Array.isArray(source.sourceProfileConditions)
      ? source.sourceProfileConditions.map(value => String(value || "").trim()).filter(Boolean)
      : [],
    sourceDataMayBeIncomplete: source.sourceDataMayBeIncomplete === true,
    sourceDataQualityNote: String(source.sourceDataQualityNote || "").trim(),
  };
}

function compareExperimentalMoney(a, b, method) {
  const aMetric = experimentalMoneyMetric(a, method);
  const bMetric = experimentalMoneyMetric(b, method);
  if (!aMetric && !bMetric) return 0;
  if (!aMetric) return 1;
  if (!bMetric) return -1;
  return bMetric.consistentBaseFishValuePer100 - aMetric.consistentBaseFishValuePer100
    || (bMetric.expectedBaseFishValuePer100 ?? -Infinity) - (aMetric.expectedBaseFishValuePer100 ?? -Infinity)
    || (bMetric.redFishChancePercent ?? -Infinity) - (aMetric.redFishChancePercent ?? -Infinity);
}

function methodMetric(zone, field, method) {
  const byMethod = zone?.[`${field}ByMethod`] || zone?.[`${field}_by_method`];
  if (byMethod && Object.prototype.hasOwnProperty.call(byMethod, method)) {
    const value = byMethod[method];
    if (field === "hasRelic") return value == null ? null : Boolean(value);
    return finiteNumberOrNull(value);
  }
  const fallback = zone?.[field];
  if (field === "hasRelic") return fallback == null ? null : Boolean(fallback);
  return finiteNumberOrNull(fallback);
}

function compareMethodMetricDescending(a, b, field, method) {
  const aValue = methodMetric(a, field, method);
  const bValue = methodMetric(b, field, method);
  if (aValue == null && bValue == null) return 0;
  if (aValue == null) return 1;
  if (bValue == null) return -1;
  return bValue - aValue;
}

function evidenceMetric(zone, field) {
  return finiteNumberOrNull(zone?.evidencePoint?.[field]);
}

function compareEvidenceMetricDescending(a, b, field) {
  const aValue = evidenceMetric(a, field);
  const bValue = evidenceMetric(b, field);
  if (aValue == null && bValue == null) return 0;
  if (aValue == null) return 1;
  if (bValue == null) return -1;
  return bValue - aValue;
}

function evidencePointMetric(point, field) {
  return finiteNumberOrNull(point?.[field]);
}

function compareEvidencePoints(a, b, field) {
  const aValue = evidencePointMetric(a.point, field);
  const bValue = evidencePointMetric(b.point, field);
  if (aValue == null && bValue == null) return 0;
  if (aValue == null) return 1;
  if (bValue == null) return -1;
  return bValue - aValue;
}

function evidenceSupport(point) {
  const observations = Number(point?.observations || 0);
  if (observations >= 10) return 3;
  if (observations >= 5) return 2;
  if (observations >= 2) return 1;
  return 0;
}

function canonicalMapFish() {
  const query = normalizeSearchText(els.mapSearch?.value || "");
  const matches = query ? state.fish.filter(item => normalizeSearchText(item.name) === query || String(item.itemId) === query) : [];
  return matches.length === 1 ? matches[0] : null;
}

function zoneEvidenceEntries(zones) {
  const selectedFish = canonicalMapFish();
  // Ranking observations do not establish a capture method. Do not show a
  // rod-only fish as harpoon evidence simply because its zone has both methods.
  if (selectedFish && !(selectedFish.methods || []).includes(state.method.map)) return [];
  return zones.flatMap(zone => zone.zoneRole === "named-table"
    ? (zone.evidenceClusters || []).map((point, clusterIndex) => ({ zone, point, clusterIndex }))
      .filter(({ point }) => !selectedFish || (point.observedFish || []).some(item => Number(item.itemId ?? item.id) === selectedFish.itemId))
    : []);
}

function zoneRoleLabel(zone) {
  if (zone.zoneRole === "broad-default") return "Broad fishing table";
  if (zone.zoneRole === "unknown") return "Unknown fishing table";
  return "Mapped fishing table";
}

function normalizeSearchText(value) {
  return String(value ?? "")
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "");
}

function settlementType(node) {
  const type = String(node?.nodeTypeLabel || node?.kind || node?.type || "").trim().toLowerCase();
  return type === "city" || type === "village" || type === "trade" ? type : "";
}

function settlementPriority(node) {
  const type = settlementType(node);
  const typePriority = type === "city" ? 300 : type === "village" ? 200 : 100;
  return Number(SETTLEMENT_PRIORITY.get(node.name) || 0) + typePriority;
}

function settlementLabelBox(x, y, width, height, placement) {
  // Match the existing one-pixel marker's CSS anchors, including its height.
  if (placement === "left") return { left: x + 1 - width - 24, top: y - 17, right: x + 1 - 24, bottom: y - 17 + height };
  if (placement === "above") return { left: x - width / 2, top: y + 1 - height - 38, right: x + width / 2, bottom: y + 1 - 38 };
  if (placement === "below") return { left: x - width / 2, top: y + 7, right: x + width / 2, bottom: y + height + 7 };
  return { left: x + 24, top: y - 17, right: x + width + 24, bottom: y - 17 + height };
}

function settlementBoxesOverlap(a, b, padding = 5) {
  return a.left < b.right + padding && a.right + padding > b.left && a.top < b.bottom + padding && a.bottom + padding > b.top;
}

function settlementIconBox(x, y, type) {
  const size = type === "city" ? 36 : type === "trade" ? 30 : 32;
  // The CSS icon is centred on x and has bottom:-1px inside a 1px marker.
  return { left: x - size / 2, top: y + 2 - size, right: x + size / 2, bottom: y + 2 };
}

let settlementLayoutCache = null;

function settlementLayout(nodes, scale, minScale) {
  const showFeaturedVillages = scale >= minScale * 1.45;
  const showAllVillages = scale >= minScale * 2.6;
  const showTradeHubs = scale >= minScale * 2.35;
  const candidates = nodes.filter(node => {
    const type = settlementType(node);
    if (!Number.isFinite(node.x) || !Number.isFinite(node.y)) return false;
    if (/^(?:undiscovered|unknown)(?:\s+area)?$/i.test(node.name)) return false;
    if (type === "city") return true;
    if (type === "village") return showAllVillages || (showFeaturedVillages && SETTLEMENT_PRIORITY.has(node.name));
    return type === "trade" && showTradeHubs;
  }).sort((a, b) => settlementPriority(b) - settlementPriority(a)
    || a.name.localeCompare(b.name) || a.x - b.x || a.y - b.y
    || String(a.id ?? a.waypointId ?? "").localeCompare(String(b.id ?? b.waypointId ?? "")));
  const fontFamily = typeof getComputedStyle === "function" && els.settlementLayer
    ? getComputedStyle(els.settlementLayer).fontFamily
    : '"Segoe UI", sans-serif';
  const signature = JSON.stringify([scale, fontFamily, candidates.map(node => [
    node.id ?? node.waypointId ?? null, node.name, node.x, node.y, settlementType(node),
  ])]);
  if (settlementLayoutCache?.signature === signature) return settlementLayoutCache.layout;

  let measure = null;
  try { measure = document.createElement("canvas").getContext("2d"); } catch { /* Conservative text-width fallback. */ }
  // Reserve all eligible icons before placing any labels. A later node's icon
  // must not paint over a higher-priority label, even if that node is offscreen.
  const iconBoxes = candidates.map(node => ({ node, box: settlementIconBox(node.x * scale, node.y * scale, settlementType(node)) }));
  const occupied = [];
  const layout = [];
  for (const node of candidates) {
    const type = settlementType(node);
    const fontSize = type === "city" ? 13 : 12;
    const name = String(node.name);
    if (measure) measure.font = `800 ${fontSize}px ${fontFamily}`;
    const textWidth = measure ? measure.measureText(name).width : name.length * fontSize * .7;
    // Include padding, borders, letter spacing and a small rounding allowance.
    // No maximum width: long place names must retain their complete label.
    const width = Math.max(72, Math.ceil(textWidth + (type === "city" ? 22 : 20) + Math.max(0, name.length - 1) * fontSize * .005 + 2));
    const height = type === "city" ? 29 : 26;
    const x = node.x * scale;
    const y = node.y * scale;
    for (const placement of ["right", "left", "above", "below"]) {
      const box = settlementLabelBox(x, y, width, height, placement);
      if (iconBoxes.some(icon => icon.node !== node && settlementBoxesOverlap(box, icon.box))) continue;
      if (occupied.some(existing => settlementBoxesOverlap(box, existing))) continue;
      occupied.push(box);
      layout.push({ node, type, x, y, placement, box });
      break;
    }
  }
  // A single scale's deterministic layout is enough. Panning never repacks it.
  settlementLayoutCache = { signature, layout };
  return layout;
}

function renderSettlementMarkers() {
  if (!els.settlementLayer) return;
  if (!state.settlementVisible || !state.map.initialized) {
    els.settlementLayer.replaceChildren();
    return;
  }
  const scale = state.map.scale;
  const visibleFrame = measureMapVisibleFrame();
  const viewportRect = els.mapViewport.getBoundingClientRect();
  const stage = els.mapViewport.closest(".map-stage");
  const blocked = stage ? $$(".map-toolbar, .zoom-controls, .fishystuff-credit, .map-towns-toggle, .capture-map-prompt:not(.is-hidden)", stage).map(control => {
    const rect = control.getBoundingClientRect();
    if (!rect.width || !rect.height) return null;
    return { left: rect.left - viewportRect.left - 7, top: rect.top - viewportRect.top - 7, right: rect.right - viewportRect.left + 7, bottom: rect.bottom - viewportRect.top + 7 };
  }).filter(Boolean) : [];
  const edgeMargin = 115;
  const markers = [];
  settlementLayout(state.nodes, scale, state.map.minScale).forEach(({ node, type, placement, x: mapX, y: mapY, box: mapBox }) => {
    const x = mapX + state.map.offsetX;
    const y = mapY + state.map.offsetY;
    if (x < visibleFrame.left - edgeMargin || y < visibleFrame.top - edgeMargin || x > visibleFrame.right + edgeMargin || y > visibleFrame.bottom + edgeMargin) return;
    const box = { left: mapBox.left + state.map.offsetX, right: mapBox.right + state.map.offsetX,
      top: mapBox.top + state.map.offsetY, bottom: mapBox.bottom + state.map.offsetY };
    // Screen edges and controls can hide a label, but never change its side.
    if (box.left < visibleFrame.left + 7 || box.top < visibleFrame.top + 7 || box.right > visibleFrame.right - 7 || box.bottom > visibleFrame.bottom - 7) return;
    if (blocked.some(blocker => settlementBoxesOverlap(box, blocker, 0))) return;
    const icon = type === "city" ? 2 : type === "trade" ? 5 : 1;
    markers.push(`<span class="settlement-marker is-${type} place-${placement}" data-map-world-x="${node.x}" data-map-world-y="${node.y}" style="left:${x}px;top:${y}px"><i aria-hidden="true"><img src="/node-icons/${icon}.png" alt=""></i><strong>${escapeHtml(node.name)}</strong></span>`);
  });
  els.settlementLayer.innerHTML = markers.join("");
}

function renderSpotPoints(zones = state.filteredZones) {
  if (!els.spotPointLayer) return;
  if (state.pendingMapLocation || state.selectedZone || state.mapFishItemId != null || els.mapRank?.value !== "evidence") {
    els.spotPointLayer.replaceChildren();
    return;
  }
  const threshold = state.map.scale < .18 ? 5 : state.map.scale < .55 ? 2 : 1;
  const margin = 70 / state.map.scale;
  const visibleFrame = measureMapVisibleFrame();
  const left = (visibleFrame.left - state.map.offsetX) / state.map.scale - margin;
  const top = (visibleFrame.top - state.map.offsetY) / state.map.scale - margin;
  const right = (visibleFrame.right - state.map.offsetX) / state.map.scale + margin;
  const bottom = (visibleFrame.bottom - state.map.offsetY) / state.map.scale + margin;
  const mapped = zoneEvidenceEntries(zones).filter(({ point }) => {
    const observations = Number(point.observations || 0);
    return observations >= threshold && point.x >= left && point.x <= right && point.y >= top && point.y <= bottom;
  });
  els.spotPointLayer.innerHTML = mapped.map(({ zone, point, clusterIndex }, index) => {
    const redCount = Number(point.observedRedSpeciesCount || 0);
    const observations = Number(point.observations || 0);
    const redClass = redCount > 0 ? " has-red-fish" : "";
    const supportClass = observations >= 10 ? " is-strong" : observations >= 5 ? " is-supported" : " is-weak";
    const label = `${zone.name} · ${number(redCount)} red-grade ${redCount === 1 ? "fish" : "fish"} evidenced nearby · ${number(observations)} ranking observations · 500-unit uncertainty`;
    const screenX = state.map.offsetX + Number(point.x) * state.map.scale;
    const screenY = state.map.offsetY + Number(point.y) * state.map.scale;
    return `<button type="button" class="fishing-spot-point${redClass}${supportClass}" data-rgb="${zone.rgb}" data-cluster-index="${clusterIndex}" data-map-world-x="${Number(point.x)}" data-map-world-y="${Number(point.y)}" style="left:${screenX}px;top:${screenY}px;--spot-delay:-${((index % 19) * .11).toFixed(2)}s" aria-label="${escapeHtml(label)}"></button>`;
  }).join("");
  $$(".fishing-spot-point", els.spotPointLayer).forEach(button => {
    const zone = state.zoneByRgb.get(Number(button.dataset.rgb));
    const point = zone?.evidenceClusters?.[Number(button.dataset.clusterIndex)];
    button.addEventListener("pointerdown", event => event.stopPropagation());
    button.addEventListener("click", event => {
      event.stopPropagation();
      focusEvidenceCluster(zone, point);
    });
  });
}

function mapFishSearchMatches(value, query) {
  const text = String(value || "").toLowerCase();
  const compact = normalizeSearchText(query);
  return !query || text.includes(String(query).toLowerCase()) || Boolean(compact && normalizeSearchText(text).includes(compact));
}

function groupMapFish(zones, catalog, method, query = "", includeUnmapped = false) {
  const known = new Map(catalog.map(fish => [Number(fish.itemId), fish]));
  const groups = new Map();
  const exact = catalog.find(fish => normalizeSearchText(fish.name) === normalizeSearchText(query) || String(fish.itemId) === query);
  const include = (fish, row = fish) => {
    const itemId = Number(fish.itemId ?? row.itemId ?? row.id);
    if (!groups.has(itemId)) groups.set(itemId, { itemId, name: fish.name || row.name || row.label,
      grade: fish.grade || row.grade, price: finiteNumberOrNull(fish.price ?? row.priceRaw ?? row.price), areas: [] });
    return groups.get(itemId);
  };
  for (const zone of zones) {
    if (!zone.active || inferZoneRole(zone) === "out-of-bounds") continue;
    const placeMatch = !exact && mapFishSearchMatches(zone.name, query);
    for (const row of zoneItemsForMethod(zone, method)) {
      const itemId = Number(row.itemId ?? row.id), fish = known.get(itemId);
      if (!Number.isFinite(itemId) || itemId <= 0 || row.isFish === false || fish?.isFish === false || (!fish && row.isFish !== true)) continue;
      if (exact ? itemId !== Number(exact.itemId) : query && !placeMatch && !mapFishSearchMatches(fish?.name || row.name || row.label, query)) continue;
      const group = include(fish || row, row);
      if (!group.areas.some(area => Number(area.rgb) === Number(zone.rgb))) group.areas.push(zone);
    }
  }
  for (const fish of catalog) {
    if (fish.isFish === false || !(fish.methods || []).includes(method)) continue;
    if ((includeUnmapped && (!query || mapFishSearchMatches(fish.name, query))) || Number(fish.itemId) === Number(exact?.itemId)) include(fish);
  }
  // An exact unsupported-method search still explains the missing assignment.
  if (exact) include(exact);
  return [...groups.values()];
}

function mapFishGradeMatches(row, grades = state.mapGrades) {
  if (row.isFish === false) return false;
  const fish = state.fishById.get(Number(row.itemId ?? row.id)) || row;
  return fish.isFish !== false && (!grades.size || grades.has(itemGradeClass(fish.grade || row.grade)));
}

function syncMapGradeButtons() {
  for (const button of $$("[data-map-grade]", els["page-map"])) {
    button.setAttribute("aria-pressed", String(state.mapGrades.has(button.dataset.mapGrade)));
  }
  $("[data-map-grade-clear]", els["page-map"]).setAttribute("aria-pressed", String(!state.mapGrades.size));
}

function mapAreaHasLocation(zone) {
  return Boolean(zone?.center && Number.isFinite(zone.center.x) && Number.isFinite(zone.center.y));
}

function selectedMapFish() {
  return state.mapFishGroups.find(fish => fish.itemId === state.mapFishItemId) || null;
}

function mapHighlightZones() {
  if (state.selectedPoint) return [];
  if (state.selectedZone && state.selectedZone.zoneRole !== "out-of-bounds") return [state.selectedZone];
  return (selectedMapFish()?.areas || []).filter(mapAreaHasLocation).slice().sort((a,b) => a.rgb - b.rgb);
}

function mapFishDetails(fish) {
  const locations = fish.areas.slice().sort((a,b) => a.name.localeCompare(b.name));
  const mapped = fish.areas.some(mapAreaHasLocation);
  const conflict = state.fishById.get(fish.itemId)?.sourceConflictNotes || [];
  const arrow = `<svg viewBox="0 0 20 20" aria-hidden="true"><path d="M5 15 15 5M6 5h9v9"/></svg>`;
  return `<div class="map-fish-details" id="fish-locations-${fish.itemId}">
        ${fish.areas.length ? `<button type="button" class="map-fish-all" data-fish-all="${fish.itemId}" ${mapped ? "" : "disabled"}>${locationSuggestionIcon()}<span>Show all locations</span>${arrow}</button>
          <div class="map-fish-locations" data-fish-locations="${fish.itemId}" role="group" aria-label="Locations for ${escapeHtml(fish.name)}">${locations.map(zone => `<button type="button" class="map-fish-area${state.selectedZone?.rgb === zone.rgb ? " is-current" : ""}" data-fish-area="${zone.rgb}" ${mapAreaHasLocation(zone) ? "" : "disabled"} aria-pressed="${state.selectedZone?.rgb === zone.rgb}">${locationSuggestionIcon()}<span><strong>${escapeHtml(zone.name)}</strong>${!mapAreaHasLocation(zone) ? `<small>Map unavailable</small>` : inferZoneRole(zone) !== "named-table" ? `<small>${escapeHtml(zoneRoleLabel(zone))}</small>` : ""}</span>${arrow}</button>`).join("")}</div>`
          : `<p class="map-fish-unavailable">No verified ${state.method.map === "harpoon" ? "harpooning" : "fishing"} location matches the current filters.</p>`}
        ${conflict.length ? `<details class="map-fish-source-note"><summary>Source information</summary><p>${escapeHtml(conflict.map(note => typeof note === "string" ? note : note.message || note.note || "Source disagreement; check audit report.").join(" "))}</p></details>` : ""}
      </div>`;
}

function mapFishCard(fish) {
  const open = fish.itemId === state.mapFishItemId;
  const note = fish.areas.length ? `${fish.areas.length} ${fish.areas.length === 1 ? "location" : "locations"}` : "Locations unavailable";
  const chevron = `<svg viewBox="0 0 20 20" aria-hidden="true"><path d="m6 8 4 4 4-4"/></svg>`;
  return `<article class="map-fish-card${open ? " is-open" : ""}" data-fish-card="${fish.itemId}">
      <button type="button" class="map-fish-head" data-map-fish="${fish.itemId}" aria-expanded="${open}" aria-controls="fish-locations-${fish.itemId}">
        <span class="result-fish-icon grade-frame ${itemGradeClass(fish.grade)}"><img src="/icon/${fish.itemId}.webp" alt="" loading="lazy" decoding="async"></span>
        <span class="map-fish-name"><strong>${escapeHtml(fish.name)}</strong><small>${note}</small></span><span class="map-fish-chevron">${chevron}</span>
      </button>
      ${open ? mapFishDetails(fish) : ""}
    </article>`;
}

// Filters and refreshed source data rebuild the list. Changing the selected
// fish only changes the details below its existing button.
function updateOpenMapFishCard() {
  if (!els.mapResults?.classList.contains("is-fish-list")) return;
  const previous = $(".map-fish-card.is-open", els.mapResults);
  const fish = selectedMapFish();
  if (previous && Number(previous.dataset.fishCard) !== fish?.itemId) {
    previous.classList.remove("is-open");
    $(".map-fish-head", previous).setAttribute("aria-expanded", "false");
    $(".map-fish-details", previous)?.remove();
  }
  if (!fish) return;
  const card = $(`[data-fish-card="${fish.itemId}"]`, els.mapResults);
  if (!card || card.classList.contains("is-open")) return;
  card.classList.add("is-open");
  $(".map-fish-head", card).setAttribute("aria-expanded", "true");
  card.insertAdjacentHTML("beforeend", mapFishDetails(fish));
}

function renderMapFishCards() {
  if (!els.mapResults?.classList.contains("is-fish-list")) return;
  const active = document.activeElement;
  const focusKey = els.mapResults.contains(active) ? [active.dataset.mapFish, active.dataset.fishArea, active.dataset.fishAll] : null;
  const listOffset = els.mapResults.scrollTop;
  const offsets = new Map($$("[data-fish-locations]", els.mapResults).map(list => [Number(list.dataset.fishLocations), list.scrollTop]));
  els.mapResults.innerHTML = state.mapFishGroups.map(mapFishCard).join("") || `<div class="map-search-empty"><strong>No matching fish</strong><small>Try another search or reset filters.</small></div>`;
  for (const list of $$("[data-fish-locations]", els.mapResults)) list.scrollTop = offsets.get(Number(list.dataset.fishLocations)) || 0;
  els.mapResults.scrollTop = listOffset;
  if (focusKey) {
    const [fish, area, all] = focusKey;
    const selector = fish ? `[data-map-fish="${Number(fish)}"]` : area ? `[data-fish-area="${Number(area)}"]` : all ? `[data-fish-all="${Number(all)}"]` : null;
    if (selector) $(selector, els.mapResults)?.focus({preventScroll: true});
  }
}

function showMapFishLocations({fit = true} = {}) {
  const fish = selectedMapFish();
  if (!fish) return;
  state.mapPointRequestId += 1;
  closeSpotDrawer();
  const mapped = fish.areas.filter(mapAreaHasLocation);
  if (fit && mapped.length) {
    // Fit the actual source areas, including disconnected parts of one table.
    const boxes = mapped.map(zone => zone.bounds || {left:zone.center.x, right:zone.center.x, top:zone.center.y, bottom:zone.center.y});
    const left = Math.min(...boxes.map(box => box.left)) - 80, right = Math.max(...boxes.map(box => box.right)) + 80;
    const top = Math.min(...boxes.map(box => box.top)) - 80, bottom = Math.max(...boxes.map(box => box.bottom)) + 80;
    const frame = measureMapVisibleFrame();
    state.map.scale = Math.min(state.map.maxScale, Math.max(state.map.minScale, Math.min(frame.width / (right-left), frame.height / (bottom-top))));
    state.map.offsetX = frame.centerX - (left+right) / 2 * state.map.scale;
    state.map.offsetY = frame.centerY - (top+bottom) / 2 * state.map.scale;
    clampMap(); applyMapTransform();
  }
  updateOpenMapFishCard();
  renderTiles(true);
}

function chooseMapFish(itemId) {
  if (state.mapFishItemId === itemId) {
    state.mapFishItemId = null;
    state.mapPointRequestId += 1;
    closeSpotDrawer();
    updateOpenMapFishCard();
    return;
  }
  state.mapFishItemId = itemId;
  showMapFishLocations();
}

function focusMapFishArea(rgb) {
  const fish = selectedMapFish();
  const zone = fish?.areas.find(area => area.rgb === rgb);
  if (!mapAreaHasLocation(zone)) return;
  state.mapPointRequestId += 1;
  focusZone(zone, {fitBounds: true});
  updateMapResultSelection();
}

function applyMapFilters() {
  const query = els.mapSearch.value.trim().toLowerCase();
  const compactQuery = normalizeSearchText(query);
  const canonicalFish = canonicalMapFish();
  const canonicalItemId = canonicalFish?.itemId ?? null;
  const rank = els.mapRank.value;
  const moneyRanking = rank === "consistent";
  if (els.mapRankExperimental) els.mapRankExperimental.hidden = !moneyRanking;
  if (els.mapMoneyExplainer) els.mapMoneyExplainer.hidden = !moneyRanking;
  const depth = els.mapDepth.value;
  const noRelic = els.mapNoRelic.checked;
  const method = state.method.map;
  let zones = state.zones.filter(zone => zone.active && zone.name && zone.zoneRole !== "out-of-bounds");
  const assignedZones = canonicalFish ? zones.filter(zone => zoneItemsForMethod(zone, method).some(item => Number(item.itemId ?? item.id) === canonicalItemId)) : [];
  zones = zones.filter(zone => zoneMatchesMethod(zone, method));
  if (depth !== "all") zones = zones.filter(zone => zone.depth === depth);
  if (noRelic) zones = zones.filter(zone => zone.dataKnown && methodMetric(zone, "hasRelic", method) === false);
  if (state.mapGrades.size) zones = zones.filter(zone => zoneItemsForMethod(zone, method).some(row => mapFishGradeMatches(row)));
  if (query) {
    zones = zones.filter(zone => {
      const methodItems = zoneItemsForMethod(zone, method);
      if (canonicalItemId != null) {
        const hasCanonicalItem = methodItems.some(item => Number(item.itemId ?? item.id) === canonicalItemId);
        return hasCanonicalItem;
      }
      const itemTerms = methodItems.map(item => `${item.name || item.label || ""} ${item.itemId || item.id || ""}`).join(" ");
      const haystack = `${zone.name} ${itemTerms || (!zone.items?.length ? zone.searchTerms || "" : "")}`.toLowerCase();
      const has = haystack.includes(query) || Boolean(compactQuery && normalizeSearchText(haystack).includes(compactQuery));
      return has;
    });
  }
  if (rank === "red") zones.sort((a,b) => compareMethodMetricDescending(a, b, "redSpeciesCount", method) || a.name.localeCompare(b.name));
  if (rank === "value") zones.sort((a,b) => compareListedFishValue(a, b, method) || compareMethodMetricDescending(a, b, "redSpeciesCount", method) || a.name.localeCompare(b.name));
  if (moneyRanking) zones.sort((a,b) => compareExperimentalMoney(a, b, method) || a.name.localeCompare(b.name));
  if (rank === "name") zones.sort((a,b) => a.name.localeCompare(b.name));
  state.filteredZones = zones;
  const fishView = rank === "fish-name" || rank === "fish-value";
  els.mapResults.classList.toggle("is-fish-list", Boolean(fishView));
  if (fishView) {
    const previousId = state.mapFishItemId;
    const queryKey = `${method}:${normalizeSearchText(query)}:${[...state.mapGrades].sort().join(",")}`;
    const expandSearch = canonicalFish && state.mapFishQueryKey !== queryKey;
    state.mapFishQueryKey = queryKey;
    state.mapFishGroups = groupMapFish(zones, state.fish, method, query, depth === "all" && !noRelic).filter(fish => mapFishGradeMatches(fish));
    state.mapFishGroups.sort((a,b) => (rank === "fish-value" ? (b.price ?? -1) - (a.price ?? -1) : 0) || a.name.localeCompare(b.name));
    if (expandSearch && state.mapFishGroups.some(fish => fish.itemId === Number(canonicalFish.itemId))) state.mapFishItemId = Number(canonicalFish.itemId);
    else if (!state.mapFishGroups.some(fish => fish.itemId === state.mapFishItemId)) state.mapFishItemId = null;
    const selected = selectedMapFish();
    if (state.selectedZone && (previousId != null || selected) && !selected?.areas.some(area => area.rgb === state.selectedZone.rgb)) closeSpotDrawer();
    if (previousId !== state.mapFishItemId) state.mapPointRequestId += 1;
    els.mapResultCount.textContent = `${state.mapFishGroups.length} fish`;
    els.mapResults.classList.toggle("has-results", true);
    renderMapFishCards();
    if (expandSearch && selected) showMapFishLocations();
    else renderTiles(true);
    return;
  }
  state.mapFishGroups = [];
  state.mapFishItemId = null;
  state.mapFishQueryKey = "";
  const tableRanking = moneyRanking || (["red", "value"].includes(rank) && !canonicalFish);
  const tableEntries = tableRanking ? zones.filter(zone => zone.tableRecommendationEligible !== false && zone.zoneRole === "named-table" && zone.dataKnown) : zones;
  els.mapResultCount.textContent = `${tableEntries.length} areas`;
  els.mapResults.classList.toggle("has-results", true);
  const resultEntries = tableEntries;
  const conflictBanner = canonicalFish?.sourceConflictNotes?.length
    ? `<details class="map-search-empty map-search-source"><summary>Source conflict <span aria-hidden="true">ⓘ</span></summary><small>${escapeHtml(canonicalFish.sourceConflictNotes.map(note => typeof note === "string" ? note : note.message || note.note || "Source disagreement; check audit report.").join(" "))}</small></details>` : "";
  const emptyCanonicalFish = Boolean(canonicalFish && resultEntries.length === 0);
  const emptyReason = assignedZones.length
    ? `${assignedZones.length} source-table assignments exist for this method, but none match these filters.`
    : `No verified ${method === "harpoon" ? "harpooning" : "fishing"}-table assignment is available in the loaded source. This is a data gap, not proof the fish cannot be caught.`;
  els.mapResults.innerHTML = conflictBanner + (emptyCanonicalFish
    ? `<div class="map-search-empty"><strong>${escapeHtml(canonicalFish.name)}</strong><span>${escapeHtml(emptyReason)}</span><small>${escapeHtml(canonicalFish.locationNote || "Try another method or clear filters. No unrelated table is substituted.")}</small></div>`
    : resultEntries.length ? resultEntries.map(entry => {
    const zone = entry;
    const resultKind = zoneRoleLabel(zone);
    if (moneyRanking) {
      const metric = experimentalMoneyMetric(zone, method);
      const iconId = method === "harpoon" ? 16154 : 16141;
      const methodLabel = method === "harpoon" ? "Harpooning" : "Fishing";
      const resultContext = `${methodLabel} table · ${depthLabel(zone.depth)}`;
      const profileContext = metric
        ? `Source profile: ${metric.rateProfileLabel || "source-selected calculator profile"}${metric.sourceProfileConditions.length ? ` (${metric.sourceProfileConditions.join("; ")})` : ""}`
        : "";
      const sourceCaveat = metric?.sourceDataMayBeIncomplete
        ? ` · Source warning: ${metric.sourceDataQualityNote || "this table may be incomplete"}`
        : "";
      const modelTitle = metric
        ? `${resultContext} · Experimental modeled P${number(metric.consistencyPercentile ?? 25)}: ${number(metric.consistentBaseFishValuePer100)} silver per 100 catches${metric.expectedBaseFishValuePer100 == null ? "" : ` · Expected average: ${number(metric.expectedBaseFishValuePer100)} silver per 100 catches`}${metric.redFishChancePercent == null ? "" : ` · Red fish chance: ${number(metric.redFishChancePercent, 2)}%`} · Deterministic binned distribution${metric.approximationErrorSilver == null ? "" : ` · Approximation within ±${number(metric.approximationErrorSilver)} silver`} · ${profileContext} · Base fish value only${sourceCaveat}`
        : `${resultContext} · Not enough rate data · This table is not scored as zero`;
      return `<button type="button" class="map-result is-money-model" data-rgb="${zone.rgb}" aria-label="${escapeHtml(`${zone.name} · ${modelTitle}`)}" aria-pressed="false"><span class="result-fish-icon result-method-icon" aria-description="${methodLabel}"><img src="/icon/${iconId}.webp" alt=""></span><strong>${escapeHtml(zone.name)}</strong>${metric ? `<span class="result-money-primary">${silver(metric.consistentBaseFishValuePer100)} / 100 catches</span><span class="result-money-secondary">${metric.redFishChancePercent == null ? "Red chance unavailable" : `${number(metric.redFishChancePercent, 2)}% red fish`}</span>` : `<span class="result-money-primary is-unavailable">Not enough rate data</span>`}</button>`;
    }
    const redFishSource = zoneItemsForMethod(zone, method);
    const allRedFish = [...new Map(redFishSource.filter(item => item.isFish !== false && item.grade === "Prize").map(item => [Number(item.itemId ?? item.id), item])).values()];
    const resultFish = canonicalFish
      ? [...new Map(redFishSource.filter(item => Number(item.itemId ?? item.id) === canonicalItemId).map(item => [Number(item.itemId ?? item.id), item])).values()]
      : allRedFish;
    const iconItem = resultFish[0] || redFishSource.find(item => item.isFish !== false) || null;
    const iconId = iconItem ? Number(iconItem.itemId ?? iconItem.id) : method === "harpoon" ? 16154 : 16141;
    const resultContext = `${resultKind} · ${depthLabel(zone.depth)}${zone.dataKnown ? "" : " · loot unknown"}`;
    const itemTitle = iconItem ? String(iconItem.name || iconItem.label || iconId) : method === "harpoon" ? "Harpooning" : "Fishing";
    return `<button type="button" class="map-result ${zone.zoneRole === "named-table" ? "" : "is-broad"}" data-rgb="${zone.rgb}" aria-description="${escapeHtml(resultContext)}" aria-pressed="false"><span class="result-fish-icon grade-frame ${itemGradeClass(iconItem?.grade)}" aria-description="${escapeHtml(itemTitle)}"><img src="/icon/${iconId}.webp" alt=""></span><strong>${escapeHtml(zone.name)}</strong></button>`;
  }).join("") : `<div class="map-search-empty"><strong>No matching areas</strong><small>Try another search or reset filters.</small></div>`);
  $$(".map-result", els.mapResults).forEach(button => {
    const zone = state.zoneByRgb.get(Number(button.dataset.rgb));
    button.addEventListener("click", () => focusZone(zone));
  });
  updateMapResultSelection();
  renderSpotPoints(zones);
  renderTiles(true);
}

function updateMapResultSelection() {
  if (!els.mapResults) return;
  for (const button of $$("[data-fish-area]", els.mapResults)) {
    const active = Number(button.dataset.fishArea) === state.selectedZone?.rgb;
    button.classList.toggle("is-current", active);
    button.setAttribute("aria-pressed", String(active));
  }
  $$(".map-result", els.mapResults).forEach(button => {
    const rgb = Number(button.dataset.rgb);
    const point = button.dataset.clusterIndex == null ? null : state.zoneByRgb.get(rgb)?.evidenceClusters?.[Number(button.dataset.clusterIndex)];
    const active = rgb === state.selectedZone?.rgb && (!point || (state.selectedPoint?.sourceKind === "ranking" && state.selectedPoint.x === Number(point.x) && state.selectedPoint.y === Number(point.y)));
    button.classList.toggle("is-selected", active);
    button.setAttribute("aria-pressed", String(active));
  });
}

function updateRegionOpacity(value = state.regionOpacityPercent) {
  const parsed = Number(value);
  const percent = Number.isFinite(parsed) ? Math.max(0, Math.min(100, Math.round(parsed))) : state.regionOpacityPercent;
  state.regionOpacityPercent = percent;
  if (els.regionOpacity) els.regionOpacity.value = String(percent);
  if (els.regionOpacityValue) els.regionOpacityValue.textContent = `${percent}%`;
  if (els.regionLayer) els.regionLayer.style.opacity = String(percent / 100);
}

function closeMapFishSuggestions() {
  els.mapFishSuggestions.hidden = true;
  els.mapSearch.setAttribute("aria-expanded", "false");
  els.mapSearch.removeAttribute("aria-activedescendant");
  state.mapFishSuggestionIndex = -1;
}

function sizeMapFishSuggestions() {
  const field = els.mapSearch.closest(".map-fish-search");
  const bounds = field.getBoundingClientRect();
  const scale = bounds.height / field.offsetHeight || 1;
  const pane = els.mapTools.getBoundingClientRect();
  const below = (Math.min(window.innerHeight, pane.bottom) - bounds.bottom) / scale;
  const above = (bounds.top - Math.max(0, pane.top)) / scale;
  const openAbove = below < 100 && above > below;
  const list = els.mapFishSuggestions;
  list.style.top = openAbove ? "auto" : "";
  list.style.bottom = openAbove ? "calc(100% + 6px)" : "";
  list.style.maxHeight = `${Math.max(0, Math.min(280, (openAbove ? above : below) - 10))}px`;
}

function renderMapFishSuggestions() {
  const query = normalizeSearchText(els.mapSearch.value);
  const seen = new Set();
  state.mapFishSuggestions = query ? state.mapFishNames.filter(item => {
    if (!mapFishGradeMatches(item)) return false;
    const name = normalizeSearchText(item.name);
    if (seen.has(name) || (!name.includes(query) && !String(item.itemId).includes(query))) return false;
    seen.add(name);
    return true;
  }) : [];
  state.mapFishSuggestionIndex = -1;
  els.mapSearch.removeAttribute("aria-activedescendant");
  els.mapFishSuggestions.innerHTML = state.mapFishSuggestions.map((item, index) =>
    `<div id="map-fish-option-${index}" class="map-fish-option" role="option" aria-selected="false" data-fish-index="${index}"><img src="/icon/${item.itemId}.webp" alt="" loading="lazy" decoding="async"><span>${escapeHtml(item.name)}</span></div>`
  ).join("");
  // Missing artwork must not leave a broken-image symbol beside the name.
  $$("img", els.mapFishSuggestions).forEach(img => img.addEventListener("error", () => { img.style.visibility = "hidden"; }, { once: true }));
  const open = state.mapFishSuggestions.length > 0 && document.activeElement === els.mapSearch;
  els.mapFishSuggestions.hidden = !open;
  els.mapSearch.setAttribute("aria-expanded", String(open));
  if (open) {
    sizeMapFishSuggestions();
    els.mapFishSuggestions.scrollTop = 0;
  }
}

function activateMapFishSuggestion(index) {
  state.mapFishSuggestionIndex = index;
  $$(".map-fish-option", els.mapFishSuggestions).forEach((option, current) => {
    option.setAttribute("aria-selected", String(current === index));
    if (current === index) {
      els.mapSearch.setAttribute("aria-activedescendant", option.id);
      option.scrollIntoView({ block: "nearest" });
    }
  });
}

function selectMapFishSuggestion(index) {
  const item = state.mapFishSuggestions[index];
  if (!item) return;
  els.mapSearch.value = item.name;
  state.mapFishQueryKey = "";
  closeMapFishSuggestions();
  applyMapFilters();
}

function bindMapFishSearch() {
  // Queries belong to this running page, never a restored browser form.
  els.mapSearch.value = "";
  closeMapFishSuggestions();
  els.mapSearch.addEventListener("input", renderMapFishSuggestions);
  els.mapSearch.addEventListener("focus", renderMapFishSuggestions);
  els.mapSearch.addEventListener("blur", closeMapFishSuggestions);
  window.addEventListener("resize", () => {
    if (!els.mapFishSuggestions.hidden) sizeMapFishSuggestions();
  });
  els.mapSearch.addEventListener("keydown", event => {
    if (event.isComposing) return;
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      if (els.mapFishSuggestions.hidden) renderMapFishSuggestions();
      const count = state.mapFishSuggestions.length;
      if (!count) return;
      event.preventDefault();
      const current = state.mapFishSuggestionIndex;
      const next = current < 0 ? (event.key === "ArrowDown" ? 0 : count - 1)
        : (current + (event.key === "ArrowDown" ? 1 : -1) + count) % count;
      activateMapFishSuggestion(next);
    } else if (event.key === "Enter") {
      if (!els.mapFishSuggestions.hidden && state.mapFishSuggestionIndex >= 0) {
        event.preventDefault();
        selectMapFishSuggestion(state.mapFishSuggestionIndex);
      } else closeMapFishSuggestions();
    } else if (event.key === "Escape" && !els.mapFishSuggestions.hidden) {
      event.preventDefault();
      closeMapFishSuggestions();
    }
  });
  els.mapFishSuggestions.addEventListener("pointerdown", event => {
    if (event.target.closest(".map-fish-option")) event.preventDefault();
  });
  els.mapFishSuggestions.addEventListener("click", event => {
    const option = event.target.closest(".map-fish-option");
    if (option) selectMapFishSuggestion(Number(option.dataset.fishIndex));
  });
  document.addEventListener("pointerdown", event => {
    if (!event.target.closest(".map-fish-search")) closeMapFishSuggestions();
  });
}

let mapFilterDetails = null;
let mapFilterPanel = null;
let mapFilterObserver = null;
let mapFilterFrame = 0;

function positionMapFilters() {
  if (!mapFilterDetails?.open || mapFilterPanel.hidden) return;
  const page = els["page-map"], summary = $("summary", mapFilterDetails);
  const bounds = page.getBoundingClientRect(), trigger = summary.getBoundingClientRect();
  const aside = els.mapTools.getBoundingClientRect();
  const scaleX = bounds.width / page.offsetWidth, scaleY = bounds.height / page.offsetHeight;
  if (!page.classList.contains("is-active") || !scaleX || !scaleY || trigger.bottom <= aside.top || trigger.top >= aside.bottom) {
    closeMapFilters(); return;
  }
  mapFilterPanel.style.width = Math.max(0, Math.min(260, page.clientWidth - 16)) + "px";
  mapFilterPanel.style.maxHeight = Math.max(0, page.clientHeight - 16) + "px";
  const size = mapFilterPanel.getBoundingClientRect(), gap = 8 * scaleX;
  const right = aside.right + gap, left = aside.left - gap - size.width;
  const preferred = right + size.width <= bounds.right - gap ? right
    : left >= bounds.left + gap ? left : trigger.left;
  const x = Math.max(bounds.left + gap, Math.min(preferred, bounds.right - gap - size.width));
  const y = Math.max(bounds.top + 8 * scaleY, Math.min(trigger.top, bounds.bottom - 8 * scaleY - size.height));
  mapFilterPanel.style.left = ((x - bounds.left) / scaleX - page.clientLeft + page.scrollLeft) + "px";
  mapFilterPanel.style.top = ((y - bounds.top) / scaleY - page.clientTop + page.scrollTop) + "px";
}

function scheduleMapFiltersPosition() {
  if (!mapFilterDetails?.open || mapFilterFrame) return;
  mapFilterFrame = window.requestAnimationFrame(() => {
    mapFilterFrame = 0;
    positionMapFilters();
    if (openSalePicker?.host === els["page-map"]) positionSalePicker();
  });
}

function syncMapFiltersOpen() {
  if (!mapFilterDetails) return;
  const opening = mapFilterDetails.open && els["page-map"].classList.contains("is-active");
  const wasHidden = mapFilterPanel.hidden;
  mapFilterPanel.hidden = !opening;
  const summary = $("summary", mapFilterDetails);
  summary.setAttribute("aria-expanded", String(opening));
  if (opening) {
    closeMapFishSuggestions();
    positionMapFilters();
    mapFilterObserver?.observe(els.mapTools);
    mapFilterObserver?.observe(els["page-map"]);
    mapFilterObserver?.observe(mapFilterPanel);
    if (wasHidden && document.activeElement === summary) $("button", mapFilterPanel).focus({preventScroll:true});
  } else {
    mapFilterObserver?.disconnect();
    if (mapFilterFrame) window.cancelAnimationFrame(mapFilterFrame);
    mapFilterFrame = 0;
    if (openSalePicker && mapFilterPanel.contains(openSalePicker.button)) dismissSalePicker();
  }
}

function closeMapFilters(restoreFocus = false) {
  if (!mapFilterDetails) return;
  mapFilterDetails.open = false;
  syncMapFiltersOpen();
  if (restoreFocus) $("summary", mapFilterDetails).focus({preventScroll:true});
}

function bindMapFilters() {
  mapFilterDetails = $(".atlas-filter-details", els.mapTools);
  mapFilterPanel = $("#mapFiltersPanel", mapFilterDetails);
  // Keep the original controls and listeners; only their popup host changes.
  els["page-map"].appendChild(mapFilterPanel);
  if (typeof ResizeObserver === "function") mapFilterObserver = new ResizeObserver(scheduleMapFiltersPosition);
  mapFilterDetails.addEventListener("toggle", syncMapFiltersOpen);
  $("[data-map-filter-close]", mapFilterPanel).addEventListener("click", () => closeMapFilters(true));
  window.addEventListener("resize", scheduleMapFiltersPosition);
  syncMapFiltersOpen();
  for (const [select, label] of [[els.mapRank, "Sort by"], [els.mapDepth, "Water type"]]) {
    const template = document.createElement("template");
    template.innerHTML = salePicker("", label, "");
    const wrapper = template.content.firstElementChild;
    wrapper.classList.add("map-filter-picker");
    select.before(wrapper);
    $("select", wrapper).replaceWith(select);
    select.hidden = true;
    select.tabIndex = -1;
    select.setAttribute("aria-hidden", "true");
    const button = $("[data-sale-picker]", wrapper);
    button.dataset.mapPicker = select.id;
    syncSalePickerLabel(button, select);
    button.addEventListener("click", () => showSalePicker(button));
    button.addEventListener("keydown", handleSalePickerKey);
    select.addEventListener("change", () => syncSalePickerLabel(button, select));
  }
  $(".map-grade-filter", els["page-map"]).addEventListener("click", event => {
    const button = event.target.closest("[data-map-grade]");
    if (button) {
      const grade = button.dataset.mapGrade;
      if (state.mapGrades.has(grade)) state.mapGrades.delete(grade);
      else state.mapGrades.add(grade);
    } else if (event.target.closest("[data-map-grade-clear]")) state.mapGrades.clear();
    else return;
    syncMapGradeButtons();
    closeMapFishSuggestions();
    if (state.selectedZone && !zoneItemsForMethod(state.selectedZone, state.method.map).some(row => mapFishGradeMatches(row))) closeSpotDrawer();
    applyMapFilters();
  });
  const mapPage = els["page-map"];
  mapPage.addEventListener("scroll", event => {
    if (openSalePicker?.host === mapPage && !openSalePicker.panel.contains(event.target)) positionSalePicker();
  }, true);
  mapPage.addEventListener("scroll", scheduleMapFiltersPosition, true);
  document.addEventListener("focusin", event => {
    if (mapFilterDetails.open && !mapFilterDetails.contains(event.target) && !mapFilterPanel.contains(event.target)
        && !openSalePicker?.panel.contains(event.target)) closeMapFilters();
  });
  document.addEventListener("pointerdown", event => {
    const picker = openSalePicker;
    const inPicker = picker?.host === mapPage && picker.panel.contains(event.target);
    if (picker?.host === mapPage && !inPicker && !picker.button.contains(event.target)) dismissSalePicker();
    if (mapFilterDetails.open && !mapFilterDetails.contains(event.target) && !mapFilterPanel.contains(event.target) && !inPicker) closeMapFilters();
  });
  document.addEventListener("keydown", event => {
    if (event.key !== "Escape" || event.defaultPrevented) return;
    if (openSalePicker?.host === mapPage) {
      event.preventDefault();
      dismissSalePicker(true);
    } else if (mapFilterDetails.open) {
      event.preventDefault();
      closeMapFilters(true);
    }
  });
  bindMapFishSearch();
  els.mapResults.addEventListener("click", event => {
    const fish = event.target.closest("[data-map-fish]");
    const area = event.target.closest("[data-fish-area]");
    const all = event.target.closest("[data-fish-all]");
    if (fish) chooseMapFish(Number(fish.dataset.mapFish));
    else if (area && !area.disabled) focusMapFishArea(Number(area.dataset.fishArea));
    else if (all && !all.disabled) showMapFishLocations();
  });
  [els.mapSearch, els.mapRank, els.mapDepth, els.mapNoRelic].forEach(control => control.addEventListener(control.tagName === "INPUT" && control.type !== "checkbox" ? "input" : "change", applyMapFilters));
  els.mapResetFilters.addEventListener("click", () => {
    els.mapSearch.value = "";
    closeMapFishSuggestions();
    els.mapRank.value = "fish-name";
    state.mapFishItemId = null;
    state.mapPointRequestId += 1;
    closeSpotDrawer();
    els.mapDepth.value = "all";
    els.mapNoRelic.checked = false;
    state.mapGrades.clear();
    syncMapGradeButtons();
    for (const button of $$("[data-map-picker]", els["page-map"])) syncSalePickerLabel(button, $("select", button.parentElement));
    dismissSalePicker();
    applyMapFilters();
  });
  els.regionOpacity.addEventListener("input", event => updateRegionOpacity(event.target.value));
  els.mapExpand.addEventListener("click", () => {
    let expanded = false;
    preserveMapVisibleFrame(() => { expanded = els["page-map"].classList.toggle("map-expanded"); });
    els.mapExpand.setAttribute("aria-pressed", String(expanded));
    els.mapExpand.textContent = expanded ? "Less map" : "More map";
  });
  els.regionToggle.addEventListener("click", () => {
    state.regionVisible = !state.regionVisible;
    renderRegions();
  });
  els.settlementToggle.addEventListener("click", () => {
    state.settlementVisible = !state.settlementVisible;
    els.settlementToggle.setAttribute("aria-pressed", String(state.settlementVisible));
    els.settlementToggle.setAttribute("aria-label", state.settlementVisible ? "Hide towns and cities" : "Show towns and cities");
    renderSettlementMarkers();
  });
}

function renderRegions() {
  const available = Boolean(state.data?.fishingRegionLayer?.tileUrlTemplate);
  els.regionToggle.disabled = !available;
  els.regionToggle.setAttribute("aria-pressed", String(available && state.regionVisible));
  els.regionToggle.setAttribute("aria-label", available ? (state.regionVisible ? "Hide FishyStuff zone-assignment colours" : "Show FishyStuff zone-assignment colours (not a fishable-water mask)") : "Fishing-region colours are unavailable");
  els.regionLayer.style.display = available && state.regionVisible ? "block" : "none";
  if (els.regionOpacityControl) els.regionOpacityControl.hidden = !available || !state.regionVisible;
  updateRegionOpacity();
  updateMapOverlayVisibility();
  if (state.map.initialized) renderTiles(true);
}

function bindCapture() {
  bindDiscardControls();
  els.cancelHaulEdit.addEventListener("click", cancelHaulEditing);
  els.haulProfileSelect.addEventListener("change", () => selectCaptureProfile(els.haulProfileSelect.value));
  els.haulSpot.addEventListener("input", onCaptureLocationInput);
  els.haulSpot.addEventListener("focus", () => renderCaptureLocationSuggestions(els.haulSpot.value, true));
  els.haulSpot.addEventListener("keydown", onCaptureLocationKeydown);
  els.haulSpot.addEventListener("blur", () => window.setTimeout(restoreLastValidCaptureLocation, 120));
  els.haulMapButton.addEventListener("click", beginCaptureMapSelection);
  els.cancelCaptureMap.addEventListener("click", cancelCaptureMapSelection);
  document.addEventListener("pointerdown", event => {
    if (!els.haulLocationCombobox.contains(event.target)) closeCaptureLocationSuggestions();
  });
  $$(".style-option").forEach(button => button.addEventListener("click", () => {
    setCaptureStyle(button.dataset.style);
  }));
  $$(".gear-option").forEach(button => button.addEventListener("click", () => {
    const container = button.closest(".gear-options");
    $$(".gear-option", container).forEach(other => {
      const active = other === button;
      other.classList.toggle("is-active", active);
      other.setAttribute("aria-pressed", String(active));
    });
    const method = container.closest("#harpoonGear") ? "harpoon" : "rod";
    state.captureEquipment[method] = button.dataset.equipment;
    markCaptureProfileCustom();
  }));
  els.haulMastery.addEventListener("input", markCaptureProfileCustom);
  $$('[data-time-mode]').forEach(button => button.addEventListener("click", () => setCaptureTimeMode(button.dataset.timeMode)));
  [els.haulHours, els.haulMinutes, els.haulExcludedHours, els.haulExcludedMinutes].forEach(input => input.addEventListener("input", updateCaptureTimeDisplays));
  els.haulStartDate.addEventListener("input", () => {
    if (els.haulStartDate.value && !els.haulEndDate.value) els.haulEndDate.value = els.haulStartDate.value;
    updateCaptureTimeDisplays();
  });
  els.haulEndDate.addEventListener("input", updateCaptureTimeDisplays);
  els.haulStartTimeButton.addEventListener("click", () => openTimePicker("start"));
  els.haulEndTimeButton.addEventListener("click", () => openTimePicker("end"));
  els.timePicker.addEventListener("click",event=>{
    const day = event.target.closest('[data-capture-day]');
    const month = event.target.closest('[data-capture-month]');
    const period = event.target.closest('[data-capture-period]'), adjust = event.target.closest('[data-capture-adjust]');
    if (period) {state.timePicker.hour = state.timePicker.hour%12+Number(period.dataset.capturePeriod);updateTimePickerVisual();}
    else if (adjust) {state.timePicker.minute = (state.timePicker.minute+Number(adjust.dataset.captureAdjust)+60)%60;updateTimePickerVisual();}
    else if (day) chooseCaptureDay(day.dataset.captureDay);
    else if (month) {
      const picker = state.timePicker, date = new Date(picker.month+"-01T12:00:00");
      date.setMonth(date.getMonth()+Number(month.dataset.captureMonth));
      picker.month = localDateTimeParts(date).date.slice(0,7);
      picker.calendarFocus = picker.month+"-01";renderCaptureCalendar();
    } else if (event.target.closest('[data-capture-today]')) chooseCaptureDay(localDateTimeParts(new Date()).date);
    else if (event.target.closest('[data-capture-back]')) capturePickerStep("date");
    else if (event.target.closest('[data-capture-time]')) capturePickerStep("time");
  });
  els.timePickerDial.addEventListener("click", event => {
    const tick = event.target.closest("[data-clock-value]");
    if (!tick || event.detail) return;
    const picker = state.timePicker;
    const value = Number(tick.dataset.clockValue);
    if (picker.stage === "hour") {
      picker.hour = Math.floor(picker.hour / 12) * 12 + value;
      selectTimePickerStage("minute");
      els.timePickerDial.focus({preventScroll:true});
    } else {
      picker.minute = value;
      updateTimePickerVisual();
    }
  });
  els.timePicker.addEventListener("keydown",captureCalendarKey);
  els.timePicker.addEventListener("change",event=>{
    if (!event.target.matches('[data-capture-minute]')) return;
    if (/^\d{1,2}$/.test(event.target.value) && Number(event.target.value)<60) state.timePicker.minute = Number(event.target.value);
    event.target.value = padTimePart(state.timePicker.minute);updateTimePickerVisual();
  });
  els.timePickerClose.addEventListener("click", () => closeTimePicker(false));
  els.timePickerCancel.addEventListener("click", () => closeTimePicker(false));
  els.timePickerDone.addEventListener("click", () => closeTimePicker(true));
  els.timePickerNow.addEventListener("click", setTimePickerNow);
  els.timePickerHour.addEventListener("click", () => selectTimePickerStage("hour"));
  els.timePickerMinute.addEventListener("click", () => selectTimePickerStage("minute"));
  document.addEventListener("pointerdown", event => {
    if (state.timePicker.target && !event.target.closest(".capture-workbench")) closeTimePicker(false, false);
  }, true);
  els.haulRangePanel.addEventListener("keydown", event => {
    if (event.key === "Escape" && state.timePicker.target) {
      event.preventDefault();
      event.stopPropagation();
      closeTimePicker(false);
    }
  });
  cancelCaptureDial = bindFishingDial(els.timePickerDial, {
    stage: () => state.timePicker.target && state.timePicker.step === "time" && state.timePicker.stage,
    value: stage => stage === "hour" ? state.timePicker.hour % 12 : state.timePicker.minute,
    select(stage, value) {
      if (stage === "hour") state.timePicker.hour = Math.floor(state.timePicker.hour/12)*12 + value;
      else state.timePicker.minute = value;
      updateTimePickerVisual();
    },
    advance: () => selectTimePickerStage("minute"),
  });
  els.timePickerDial.addEventListener("keydown", event => {
    if (event.target !== els.timePickerDial && ["Enter"," "].includes(event.key)) return;
    const direction = event.key === "ArrowUp" || event.key === "ArrowRight" ? 1 : event.key === "ArrowDown" || event.key === "ArrowLeft" ? -1 : 0;
    if (direction) {
      event.preventDefault();
      if (state.timePicker.stage === "hour") state.timePicker.hour = (state.timePicker.hour + direction + 24) % 24;
      else state.timePicker.minute = (state.timePicker.minute + direction + 60) % 60;
      updateTimePickerVisual();
    } else if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      if (state.timePicker.stage === "hour") selectTimePickerStage("minute");
      else closeTimePicker(true);
    }
  });
  els.tankFiles.addEventListener("change", () => setFiles([...els.tankFiles.files].filter(isScreenshotFile)));
  const capturePage = $("#page-capture");
  capturePage.addEventListener("dragenter", event => {
    if (![...(event.dataTransfer?.types || [])].includes("Files")) return;
    event.preventDefault();
    captureDragDepth += 1;
    els.dropZone.classList.add("is-over");
  });
  capturePage.addEventListener("dragover", event => {
    if (![...(event.dataTransfer?.types || [])].includes("Files")) return;
    event.preventDefault();
    if (event.dataTransfer) event.dataTransfer.dropEffect = "copy";
    els.dropZone.classList.add("is-over");
  });
  capturePage.addEventListener("dragleave", event => {
    if (![...(event.dataTransfer?.types || [])].includes("Files")) return;
    captureDragDepth = Math.max(0, captureDragDepth - 1);
    if (!captureDragDepth) els.dropZone.classList.remove("is-over");
  });
  capturePage.addEventListener("drop", event => {
    event.preventDefault();
    captureDragDepth = 0;
    els.dropZone.classList.remove("is-over");
    addScreenshotFiles([...(event.dataTransfer?.files || [])], "drop");
  });
  document.addEventListener("paste", event => {
    if (!capturePage.classList.contains("is-active")) return;
    const images = [...(event.clipboardData?.items || [])]
      .filter(item => item.kind === "file" && item.type.startsWith("image/"))
      .map(item => item.getAsFile())
      .filter(Boolean);
    if (!images.length) return;
    event.preventDefault();
    addScreenshotFiles(images, "clipboard");
  });
  els.scanButton.addEventListener("click", scanScreenshots);
  els.manualAddButton.addEventListener("click", addManualFish);
  els.saveHaulButton.addEventListener("click", saveHaul);
}

function setFiles(files) {
  state.files = files;
  els.fileList.innerHTML = files.length ? files.map((file,index) => `<span class="file-pill">${index + 1}. ${escapeHtml(file.name)} · ${(file.size/1024).toFixed(0)} KB</span>`).join("") : "<span>No screenshots selected</span>";
  els.scanButton.disabled = files.length === 0;
}

function isScreenshotFile(file) {
  if (!file) return false;
  if (String(file.type || "").startsWith("image/")) return true;
  return /\.(png|jpe?g|webp)$/i.test(String(file.name || ""));
}

function addScreenshotFiles(files, source) {
  const accepted = files.filter(isScreenshotFile);
  if (!accepted.length) {
    showToast("Drop or paste a PNG, JPG, or WebP screenshot.", true);
    return;
  }
  const identities = new Set(state.files.map(file => `${file.name}|${file.size}|${file.lastModified}|${file.type}`));
  const additions = accepted.filter(file => {
    const identity = `${file.name}|${file.size}|${file.lastModified}|${file.type}`;
    if (identities.has(identity)) return false;
    identities.add(identity);
    return true;
  });
  setFiles([...state.files, ...additions]);
  if (!additions.length) {
    showToast("That screenshot is already in this haul.");
    return;
  }
  const origin = source === "clipboard" ? "pasted" : "dropped";
  showToast(`${additions.length} screenshot${additions.length === 1 ? "" : "s"} ${origin}.`);
}

async function resolveCatchIdentities(payload) {
  const rawCatches = Array.isArray(payload.catches)
    ? payload.catches
    : Array.isArray(payload.items)
      ? payload.items
      : [];
  const hasAmbiguity = rawCatches.some(item => Array.isArray(item.candidateItems) && item.candidateItems.length > 1);
  const zone = findZoneByInput(els.haulSpot.value);
  if (!hasAmbiguity || !zone) return { catches: rawCatches, contextResolvedSlots: 0 };

  try {
    const method = state.method.capture;
    const detail = await request(`/api/zone/${Number(zone.rgb)}?method=${encodeURIComponent(method)}`);
    if (detail.available === false) return { catches: rawCatches, contextResolvedSlots: 0 };
    const rows = Array.isArray(detail.speciesRows)
      ? detail.speciesRows
      : Array.isArray(detail.items)
        ? detail.items
        : [];
    const availableIds = new Set(rows.filter(row => {
      const methods = row.catchMethods || row.methods || (row.catchMethod ? [row.catchMethod] : []);
      return !methods.length || methods.includes(method);
    }).map(row => Number(row.itemId ?? row.id)).filter(Number.isFinite));

    let contextResolvedSlots = 0;
    const catches = rawCatches.map(item => {
      const candidates = Array.isArray(item.candidateItems) ? item.candidateItems : [];
      if (candidates.length <= 1) return item;
      const possibleHere = candidates.filter(candidate => availableIds.has(Number(candidate.itemId)));
      if (possibleHere.length !== 1) return item;
      const chosen = possibleHere[0];
      const visualVerified = item.visualTemplateVerified === true && Number(item.conflictingSlotCount || 0) === 0;
      if (visualVerified) contextResolvedSlots += Number(item.count || 0);
      return {
        ...item,
        itemId: Number(chosen.itemId),
        name: chosen.name,
        grade: chosen.grade,
        price: chosen.price,
        iconUrl: chosen.iconUrl,
        identityStatus: "identified",
        resolvedItemId: Number(chosen.itemId),
        resolvedName: chosen.name,
        contextResolved: true,
        allSlotsVerified: visualVerified,
      };
    });
    return { catches, contextResolvedSlots };
  } catch {
    // Recognition remains usable offline; shared artwork simply stays marked
    // for review when its exact table cannot be loaded.
    return { catches: rawCatches, contextResolvedSlots: 0 };
  }
}

async function scanScreenshots() {
  if (!state.files.length) return;
  // The screenshot can be scanned before its exact fishing table is known.
  // Ambiguous fish stay in review until the player confirms their identities.

  const original = els.scanButton.innerHTML;
  els.scanButton.disabled = true;
  els.scanButton.innerHTML = `<span class="spinner" style="width:18px;height:18px;border-width:2px"></span>Recognizing locally…`;
  const form = new FormData();
  // Send only generic in-memory part names to the localhost recognizer.  The
  // user's original filename and path are never included in the request.
  state.files.forEach((file, index) => form.append("screenshots", file, `tank-frame-${index + 1}.img`));
  try {
    const result = await request("/api/recognize", { method: "POST", body: form });
    const payload = result.result || result;
    if (payload.status === "error") throw new Error(payload.message || "Recognition failed");
    const resolved = await resolveCatchIdentities(payload);
    const catches = resolved.catches;
    state.review = {
      catches: catches.map(item => {
        const itemId = Number(item.resolvedItemId ?? item.itemId);
        const catalog = state.fishById.get(itemId) || {};
        const ambiguousCandidates = Array.isArray(item.candidateItems) ? item.candidateItems : [];
        const unresolvedIdentity = item.identityStatus === "ambiguous" && item.resolvedItemId == null;
        return {
          itemId,
          name: item.name || catalog.name || String(item.itemId),
          count: Number(item.count || 0),
          price: unresolvedIdentity ? 0 : Number(item.price ?? catalog.price ?? 0),
          grade: unresolvedIdentity ? "" : item.grade || catalog.grade || "",
          verified: item.allSlotsVerified === true,
          ambiguousCandidates,
          contextResolved: item.contextResolved === true,
          source: "recognizer",
        };
      }).filter(item => item.count > 0),
      tank: payload.tank || {},
      scan: payload.scan || {},
      review: payload.review || {},
      recognizerVersion: payload.recognizerVersion || "",
      contextResolvedSlots: resolved.contextResolvedSlots,
      manuallyEdited: false,
    };
    renderReview();
    showToast(`Recognized ${number(totalReviewFish())} retained fish.`);
  } catch (error) {
    showToast(error.message, true);
  } finally {
    els.scanButton.disabled = false;
    els.scanButton.innerHTML = original;
  }
}

function totalReviewFish() {
  return state.review?.catches.reduce((sum,item) => sum + Number(item.count || 0), 0) || 0;
}

function totalReviewValue() {
  return fishValueSummary(state.review?.catches || []).total;
}

function reviewState() {
  if (!state.review) return { label: "Not scanned", unresolved: 0, verified: false };
  const recognizerUncertain = Math.max(
    0,
    Number(state.review.review?.uncertainCatchSlots || 0) - Number(state.review.contextResolvedSlots || 0),
  );
  const conflicting = Number(state.review.scan?.conflictingSlotObservations || 0);
  const catchUncertain = state.review.catches.reduce(
    (sum, item) => sum + (item.verified ? 0 : Number(item.count || 0)),
    0,
  );
  const unresolved = Math.max(recognizerUncertain, conflicting, catchUncertain);
  const verified = !state.review.manuallyEdited && unresolved === 0 && state.review.catches.length > 0;
  if (unresolved > 0) return { label: `${number(unresolved)} to check`, unresolved, verified: false };
  if (state.review.manuallyEdited) return { label: "Reviewed", unresolved: 0, verified: false };
  return { label: verified ? "Verified" : "Reviewed", unresolved: 0, verified };
}

function renderReview() {
  if (!state.review) {
    els.reviewEmpty.classList.remove("is-hidden");
    els.reviewContent.classList.add("is-hidden");
    return;
  }
  els.reviewEmpty.classList.add("is-hidden");
  els.reviewContent.classList.remove("is-hidden");
  els.reviewCount.textContent = number(totalReviewFish());
  const reviewValue = fishValueSummary(state.review.catches);
  els.reviewValue.textContent = reviewValue.total == null ? "Unknown" : silver(reviewValue.total);
  els.reviewValue.ariaDescription = fishValueDescription(reviewValue);
  const coverage = state.review.scan?.completeTankCoverage;
  const unique = state.review.scan?.uniqueSlotsObserved;
  els.reviewCoverage.textContent = coverage === true ? "Complete" : Number.isFinite(Number(unique)) ? `${number(unique)}/100` : "Reviewed";
  const currentReview = reviewState();
  els.reviewConfidence.textContent = currentReview.label;
  els.recognizedFish.innerHTML = state.review.catches.length ? state.review.catches.map((item,index) => `<div class="recognized-row" data-index="${index}">
    <span class="recognized-icon grade-frame ${itemGradeClass(item.grade)}" aria-description="${escapeHtml(item.name)}${item.price ? ` · ${silver(item.price)} each` : ""}"><img src="/icon/${item.itemId}.webp" alt=""></span>
    <div><strong>${escapeHtml(item.name)}</strong></div>
    <div class="count-control"><button type="button" data-delta="-1" aria-label="Decrease">−</button><span>${number(item.count)}</span><button type="button" data-delta="1" aria-label="Increase">+</button></div>
    <button type="button" class="remove-fish" aria-label="Remove fish">×</button>
  </div>`).join("") : `<div class="empty-state compact"><strong>No retained fish</strong><p>Add a fish manually if the tank was not recognized correctly.</p></div>`;
  $$(".recognized-row", els.recognizedFish).forEach(row => {
    const index = Number(row.dataset.index);
    $$('[data-delta]', row).forEach(button => button.addEventListener("click", () => {
      state.review.manuallyEdited = true;
      state.review.catches[index].count = Math.max(0, state.review.catches[index].count + Number(button.dataset.delta));
      if (state.review.catches[index].count === 0) state.review.catches.splice(index,1);
      renderReview();
    }));
    $(".remove-fish", row).addEventListener("click", () => { state.review.manuallyEdited = true; state.review.catches.splice(index,1); renderReview(); });
  });
}

function addManualFish() {
  const name = els.manualFish.value.trim();
  const fish = state.fish.find(item => item.name.toLowerCase() === name.toLowerCase());
  if (!fish) { showToast("Choose a fish from the list.", true); return; }
  if (!state.review) state.review = { catches: [], tank: {}, scan: {}, review: {}, manuallyEdited: true };
  state.review.manuallyEdited = true;
  const existing = state.review.catches.find(item => item.itemId === fish.itemId);
  if (existing) existing.count += 1;
  else state.review.catches.push({ itemId: fish.itemId, name: fish.name, count: 1, price: fish.price, grade: fish.grade || "", verified: true, source: "manual" });
  els.manualFish.value = "";
  renderReview();
}

function locationSuggestionScore(label, meta, query) {
  const normalized = String(query || "").trim().toLowerCase();
  if (!normalized) return 0;
  const text = String(label || "").toLowerCase();
  const details = String(meta || "").toLowerCase();
  const tokens = normalized.split(/\s+/).filter(Boolean);
  if (!tokens.every(token => text.includes(token) || details.includes(token))) return null;
  if (text === normalized) return 0;
  if (text.startsWith(normalized)) return 1;
  if (text.split(/[^a-z0-9]+/).some(word => word.startsWith(normalized))) return 2;
  if (text.includes(normalized)) return 3;
  return 4;
}

function captureLocationSuggestionGroups(query = "") {
  const nodes = state.nodes.map(node => {
    const label = node.duplicateName ? (node.displayName || node.name) : node.name;
    const meta = nodeFishingZone(node) ? "Landmark · Fishing table found" : "Landmark · Choose on map";
    return { type: "node", label, meta, value: node, score: locationSuggestionScore(label, meta, query) };
  }).filter(item => item.score != null).sort((a,b) => a.score - b.score || a.label.localeCompare(b.label));
  const zones = state.zones.filter(usableFishingZone).map(zone => {
    const meta = `Fishing spot · ${depthLabel(zone.depth)}`;
    return { type: "zone", label: zone.name, meta, value: zone, score: locationSuggestionScore(zone.name, meta, query) };
  }).filter(item => item.score != null).sort((a,b) => a.score - b.score || a.label.localeCompare(b.label));
  return { nodes, zones };
}

function locationSuggestionIcon() {
  return `<svg class="location-pin-icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M20 10c0 6-8 12-8 12S4 16 4 10a8 8 0 0 1 16 0Z"/><circle cx="12" cy="10" r="3"/></svg>`;
}

function renderCaptureLocationSuggestions(query = els.haulSpot.value, forceOpen = false) {
  const groups = captureLocationSuggestionGroups(query);
  state.captureSuggestions = [...groups.zones, ...groups.nodes];
  state.captureSuggestionIndex = -1;
  const sections = [];
  let index = 0;
  for (const [heading, items] of [["Fishing spots", groups.zones], ["Map landmarks", groups.nodes]]) {
    if (!items.length) continue;
    sections.push(`<div class="location-suggestion-group">${heading}</div>`);
    sections.push(items.map(item => {
      const optionIndex = index++;
      return `<button id="haul-location-option-${optionIndex}" type="button" class="location-suggestion" role="option" aria-selected="false" data-suggestion-index="${optionIndex}" data-type="${item.type}"><span class="location-suggestion-icon">${locationSuggestionIcon()}</span><span class="location-suggestion-copy"><strong>${escapeHtml(item.label)}</strong><small>${escapeHtml(item.meta)}</small></span></button>`;
    }).join(""));
  }
  els.haulLocationSuggestions.innerHTML = sections.join("");
  const shouldOpen = forceOpen && state.captureSuggestions.length > 0;
  els.haulLocationSuggestions.classList.toggle("is-hidden", !shouldOpen);
  els.haulSpot.setAttribute("aria-expanded", String(shouldOpen));
  els.haulSpot.removeAttribute("aria-activedescendant");
  $$(".location-suggestion", els.haulLocationSuggestions).forEach(option => {
    option.addEventListener("mousedown", event => event.preventDefault());
    option.addEventListener("click", () => selectCaptureLocationSuggestion(Number(option.dataset.suggestionIndex)));
    option.addEventListener("pointerenter", () => setActiveCaptureLocationSuggestion(Number(option.dataset.suggestionIndex)));
  });
}

function closeCaptureLocationSuggestions() {
  state.captureSuggestionIndex = -1;
  els.haulLocationSuggestions.classList.add("is-hidden");
  els.haulSpot.setAttribute("aria-expanded", "false");
  els.haulSpot.removeAttribute("aria-activedescendant");
}

function setActiveCaptureLocationSuggestion(index) {
  const count = state.captureSuggestions.length;
  if (!count) return;
  const normalized = ((index % count) + count) % count;
  state.captureSuggestionIndex = normalized;
  $$(".location-suggestion", els.haulLocationSuggestions).forEach((option, optionIndex) => {
    const active = optionIndex === normalized;
    option.classList.toggle("is-active", active);
    option.setAttribute("aria-selected", String(active));
    if (active) {
      els.haulSpot.setAttribute("aria-activedescendant", option.id);
      option.scrollIntoView({ block: "nearest" });
    }
  });
}

function commitCaptureLocation(location) {
  state.captureLocation = location || null;
  if (location) state.captureLastValidLocation = location;
  renderCaptureLocationResolution();
  return state.captureLocation;
}

function selectCaptureLocationSuggestion(index) {
  const suggestion = state.captureSuggestions[index];
  if (!suggestion) return;
  els.haulSpot.value = suggestion.label;
  closeCaptureLocationSuggestions();
  if (suggestion.type === "zone") {
    const zone = suggestion.value;
    commitCaptureLocation({ type: "zone", inputKey: captureInputKey(suggestion.label), inputValue: suggestion.label, locationName: zone.name, node: null, zone, requiresExactClick: false, source: "fishing-region" });
    return;
  }
  const location = commitCaptureLocation(nodeLocation(suggestion.label, suggestion.value));
  if (!location.zone) chooseCapturePointOnMap(location);
}

function onCaptureLocationKeydown(event) {
  if (event.key === "ArrowDown" || event.key === "ArrowUp") {
    event.preventDefault();
    if (els.haulLocationSuggestions.classList.contains("is-hidden")) renderCaptureLocationSuggestions(els.haulSpot.value, true);
    const delta = event.key === "ArrowDown" ? 1 : -1;
    const start = state.captureSuggestionIndex < 0 ? (delta > 0 ? 0 : state.captureSuggestions.length - 1) : state.captureSuggestionIndex + delta;
    setActiveCaptureLocationSuggestion(start);
    return;
  }
  if (event.key === "Enter") {
    const exactIndex = state.captureSuggestions.findIndex(item => item.label.toLowerCase() === els.haulSpot.value.trim().toLowerCase());
    const choice = state.captureSuggestionIndex >= 0 ? state.captureSuggestionIndex : exactIndex;
    if (choice >= 0) {
      event.preventDefault();
      selectCaptureLocationSuggestion(choice);
    }
    return;
  }
  if (event.key === "Escape") {
    event.preventDefault();
    closeCaptureLocationSuggestions();
  }
}

function restoreLastValidCaptureLocation() {
  closeCaptureLocationSuggestions();
  if (state.pendingMapLocation) return;
  // Opening the desktop launcher moves focus out of the webview. A delayed
  // blur must not replace a partially typed location while the user is away.
  if (document.documentElement.hasAttribute("data-atelier") &&
      (!document.hasFocus() || !$("#page-capture").classList.contains("is-active") ||
       document.activeElement === els.haulSpot)) return;
  const value = els.haulSpot.value.trim();
  if (!value) {
    state.captureLocation = null;
    state.captureLastValidLocation = null;
    renderCaptureLocationResolution();
    return;
  }
  if (state.captureLocation?.inputKey === captureInputKey(value) || findNodeByInput(value) || directZoneByInput(value)) return;
  const last = state.captureLastValidLocation;
  if (last) {
    els.haulSpot.value = last.inputValue || last.locationName || last.zone?.name || "";
    state.captureLocation = last;
  } else {
    els.haulSpot.value = "";
    state.captureLocation = null;
  }
  renderCaptureLocationResolution();
}

function usableFishingZone(zone) {
  return Boolean(zone?.name && Number.isFinite(zone.rgb) && zone.active !== false
    && !["out-of-bounds", "unknown"].includes(inferZoneRole(zone)));
}

function findNodeByInput(name) {
  const key = captureInputKey(name);
  const labels = state.nodes.filter(node => captureInputKey(node.displayName) === key);
  if (labels.length === 1) return labels[0];
  const matches = state.nodes.filter(node => captureInputKey(node.name) === key);
  return matches.length === 1 ? matches[0] : null;
}

function directZoneByInput(name) {
  const key = captureInputKey(name);
  const matches = state.zones.filter(zone => usableFishingZone(zone) && captureInputKey(zone.name) === key);
  return matches.length === 1 ? matches[0] : null;
}

function captureInputKey(value = els.haulSpot?.value) {
  return String(value || "").trim().toLowerCase();
}

// The same bootstrap already contains the service's exact lookup for each
// landmark. A generic terrain table is a map anchor, not a named fishing spot.
function nodeFishingZone(node) {
  if (node.requiresExactClick || node.ambiguous || node.zoneBoundaryAmbiguous) return null;
  const zone = state.zoneByRgb.get(node.zoneRgb);
  return usableFishingZone(zone) && zone.zoneRole === "named-table" ? zone : null;
}

function nodeLocation(name, node) {
  const zone = nodeFishingZone(node);
  return {
    type: "node",
    inputKey: captureInputKey(name),
    inputValue: String(name).trim(),
    locationName: node.name,
    node,
    zone,
    requiresExactClick: !zone,
    anchor: Number.isFinite(node.x) && Number.isFinite(node.y) ? { x: node.x, y: node.y } : null,
    source: zone ? "node-resolver" : "exact-click-required",
  };
}

function locationFromName(name) {
  const inputKey = captureInputKey(name);
  if (!inputKey) return null;
  const zone = directZoneByInput(name);
  if (zone) return { type: "zone", inputKey, inputValue: String(name).trim(), locationName: zone.name, node: null, zone, requiresExactClick: false, source: "fishing-region" };
  const node = findNodeByInput(name);
  return node ? nodeLocation(name, node) : null;
}

function resolveCaptureLocation(name = els.haulSpot?.value) {
  const inputKey = captureInputKey(name);
  return state.captureLocation?.inputKey === inputKey ? state.captureLocation : locationFromName(name);
}

function onCaptureLocationInput() {
  const inputValue = els.haulSpot.value;
  if (!captureInputKey(inputValue)) state.captureLastValidLocation = null;
  commitCaptureLocation(resolveCaptureLocation(inputValue));
  renderCaptureLocationSuggestions(inputValue, true);
}

function renderCaptureLocationResolution() {
  if (!els.haulLocationMessage) return;
  const location = resolveCaptureLocation();
  els.haulLocationMessage.classList.add("is-hidden");
  els.haulLocationMessage.classList.remove("needs-map");
  els.haulLocationMessage.textContent = "";
  if (!location) return;
  els.haulLocationMessage.classList.remove("is-hidden");


  if (location.type === "node") {
    const nodeName = location.locationName || location.node?.name || location.inputValue;
    if (location.zone) {
      els.haulLocationMessage.innerHTML = `<span class="location-resolution-copy"><strong>Node · ${escapeHtml(nodeName)}</strong><small>Fishing table · ${escapeHtml(location.zone.name)}</small></span>`;
      return;
    }
    els.haulLocationMessage.classList.add("needs-map");
    els.haulLocationMessage.innerHTML = `<span class="location-resolution-copy"><strong>Node · ${escapeHtml(nodeName)}</strong><small>Choose water on the map</small></span><button type="button" class="location-map-action">Choose on map</button>`;
    const action = $(".location-map-action", els.haulLocationMessage);
    if (action) action.addEventListener("click", () => chooseCapturePointOnMap(location));
    return;
  }
  const primary = location.type === "map"
    ? `Map · ${escapeHtml(location.locationName || location.inputValue || "Point selected")}`
    : "Fishing spot selected";
  els.haulLocationMessage.innerHTML = `<span class="location-resolution-copy"><strong>${primary}</strong><small>Fishing table · ${escapeHtml(location.zone?.name || location.locationName)}</small></span>`;
}

function beginCaptureMapSelection() {
  closeCaptureLocationSuggestions();
  const location = resolveCaptureLocation();
  if (location?.type === "node") {
    chooseCapturePointOnMap(location);
    return;
  }
  chooseCapturePointOnMap(null, location?.point || location?.zone?.center || null);
}

function chooseCapturePointOnMap(location = null, anchorOverride = null, scope = "capture") {
  const nodeLocation = location?.type === "node" ? location : null;
  const anchor = anchorOverride || nodeLocation?.point || nodeLocation?.anchor;
  state.pendingMapLocation = {
    scope,
    inputValue: nodeLocation?.inputValue || "",
    locationName: nodeLocation?.locationName || "",
    node: nodeLocation?.node || null,
    anchor,
  };
  state.selectedZone = null;
  state.selectedPoint = null;
  renderSpotPoints(state.filteredZones);
  state.spotRequestId += 1;
  renderEmptySpotDrawer();
  updateMapResultSelection();
  els.captureMapPromptText.textContent = nodeLocation ? `Click the water near ${nodeLocation.locationName}` : "Click the water where you fished";
  els.captureMapPrompt.classList.remove("is-hidden");
  navigate("map");
  setSpotDrawerOpen(false);
  const selection = state.pendingMapLocation;
  window.requestAnimationFrame(() => {
    if (state.pendingMapLocation !== selection) return;
    if (!state.map.initialized) homeMap({ mainland: true });
    if (anchor && Number.isFinite(anchor.x) && Number.isFinite(anchor.y)) {
      const frame = measureMapVisibleFrame();
      state.map.scale = Math.min(Math.max(state.map.scale, nodeLocation ? 1.6 : .72), state.map.maxScale);
      state.map.offsetX = frame.centerX - anchor.x * state.map.scale;
      state.map.offsetY = frame.centerY - anchor.y * state.map.scale;
      clampMap();
      applyMapTransform();
      renderTiles(true);
      showPin(anchor.x, anchor.y, Boolean(nodeLocation));
    } else {
      els.mapPin.classList.add("is-hidden");
    }
  });
}

function cancelCaptureMapSelection() {
  const scope = state.pendingMapLocation?.scope || "capture";
  state.pendingMapLocation = null;
  els.captureMapPrompt.classList.add("is-hidden");
  navigate(scope === "stats" ? "stats" : "capture");
  if (scope === "stats") renderStatsLocationSelection();
  else renderCaptureLocationResolution();
}

function findZoneByInput(name) {
  return resolveCaptureLocation(name)?.zone || null;
}

async function saveHaul() {
  const location = resolveCaptureLocation();
  const zone = location?.zone || null;
  const method = state.method.capture;
  const masteryText = els.haulMastery.value.trim();
  const mastery = wholeAmount(masteryText);
  if (!location) { showToast("Choose a suggested node, fishing spot, or map point.", true); els.haulSpot.focus(); return; }
  if (!zone && location.type === "node") { chooseCapturePointOnMap(location); return; }
  if (!zone) { showToast("Choose a fishing spot or an exact point on the map.", true); els.haulSpot.focus(); return; }
  if (!Number.isFinite(mastery) || mastery < 0 || mastery > Number(els.haulMastery.max || 3000)) { showToast("Enter the fishing mastery used for this haul.", true); els.haulMastery.focus(); return; }
  const autoFishingReductionPercent = method === "rod" ? Math.max(0, Math.min(66.67, Number(state.captureAutoFishingReductionPercent) || 0)) : null;
  const autoFishingDelay = method === "rod" && els.haulStyle.value === "afk" ? autoFishingDelaySeconds(autoFishingReductionPercent) : null;
  const resourceLevel = method === "rod" ? (els.haulResourceLevel.value || null) : null;
  if (!state.review || totalReviewFish() <= 0) { showToast("Review at least one recognized fish before saving.", true); return; }
  const timeDetails = captureTimeDetails();
  if (timeDetails.error) { showToast(timeDetails.error, true); timeDetails.focus?.focus(); return; }
  const editingSession = state.editingSessionId
    ? state.sessions.find(session => String(session.id) === String(state.editingSessionId)) || null
    : null;
  const soldAmountText = editingSession ? els.haulSoldAmount.value.trim() : "";
  const soldAmount = soldAmountText ? wholeAmount(soldAmountText) : null;
  if (soldAmountText && (!Number.isFinite(soldAmount) || soldAmount <= 0 || soldAmount > 100_000_000_000_000)) {
    showToast("Enter the actual silver received, or leave it blank if this haul was not sold.", true);
    els.haulSoldAmount.focus();
    return;
  }
  const selectedProfile = state.fishingProfiles.find(profile => profile.id === state.captureProfileId) || null;
  const preserveProfileSnapshot = Boolean(editingSession && !state.editingProfileDetached);
  const valuationProfile = selectedProfile || editingSession || (activeProfile()?.method === method ? activeProfile() : null);
  const currentReview = reviewState();
  const pointX = Number(location?.point?.x);
  const pointY = Number(location?.point?.y);
  const exactMapPoint = Number.isFinite(pointX) && Number.isFinite(pointY)
    ? { x: Math.round(pointX), y: Math.round(pointY) }
    : null;
  const preservedProfileId = editingSession?.profileId || editingSession?.profile_id || editingSession?.setupId || editingSession?.setup_id || null;
  const preservedProfileName = editingSession?.profileName || editingSession?.profile_name || editingSession?.setupName || editingSession?.setup_name || null;
  const preserveRecognition = Boolean(editingSession && !state.review.manuallyEdited);
  const payload = {
    ...(timeDetails.caughtAt
      ? { caughtAt: timeDetails.caughtAt }
      : editingSession?.caughtAt || editingSession?.caught_at
        ? { caughtAt: editingSession.caughtAt || editingSession.caught_at }
        : {}),
    method,
    zoneRgb: zone.rgb,
    zoneName: zone.name,
    locationName: location.locationName || zone.name,
    ...(exactMapPoint ? { point: exactMapPoint } : {}),
    depth: zone.depth,
    style: els.haulStyle.value,
    mastery,
    equipment: state.captureEquipment[method],
    profileId: selectedProfile?.id || (preserveProfileSnapshot ? preservedProfileId : null),
    profileName: selectedProfile?.name || (preserveProfileSnapshot ? preservedProfileName : null),
    fishingRank: valuationProfile?.fishingRank || null,
    fishingLevel: valuationProfile?.fishingLevel || null,
    resourceLevel,
    autoFishingReductionPercent,
    autoFishingDelaySeconds: autoFishingDelay,
    tradingRank: valuationProfile?.tradingRank || null,
    tradingLevel: valuationProfile?.tradingLevel || null,
    keepFrom: els.haulKeep.value,
    ...fishingActivity.saveFields(),
    durationMinutes: timeDetails.durationMinutes,
    excludedMinutes: timeDetails.excludedMinutes,
    startedAt: timeDetails.startedAt,
    endedAt: timeDetails.endedAt,
    catches: state.review.catches.map(item => ({ itemId: item.itemId, name: item.name, count: Number(item.count), price: Number(item.price || 0), grade: item.grade || "" })),
    recognition: {
      recognizerVersion: state.review.recognizerVersion,
      completeTankCoverage: state.review.scan?.completeTankCoverage ?? null,
      uncertainCatchSlots: currentReview.unresolved,
      conflictingSlotObservations: Number(state.review.scan?.conflictingSlotObservations || 0),
      contextResolvedSlots: Number(state.review.contextResolvedSlots || 0),
      manuallyEdited: Boolean(state.review.manuallyEdited),
      frameCount: Number(state.review.scan?.frames?.length || state.files.length || 0),
    },
    source: preserveRecognition ? (state.review.originalSource || editingSession.source || "manual") : currentReview.verified ? "recognizer" : "recognizer-reviewed",
    verificationStatus: preserveRecognition ? (state.review.originalVerificationStatus || editingSession.verificationStatus || editingSession.verification_status || "reviewed") : currentReview.verified ? "verified" : "reviewed",
  };
  els.saveHaulButton.disabled = true;
  els.saveHaulLabel.textContent = "Saving…";
  try {
    const wasEditing = Boolean(editingSession);
    const endpoint = wasEditing ? `/api/sessions/${encodeURIComponent(editingSession.id)}` : "/api/sessions";
    const savedSession = await request(endpoint, { method: wasEditing ? "PUT" : "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(payload) });
    if (wasEditing) {
      const originalSaleAmount = String(els.haulSoldAmount.dataset.original || "").trim();
      if (soldAmount !== (originalSaleAmount ? wholeAmount(originalSaleAmount) : null)) {
        if (!soldAmountText && originalSaleAmount) {
          await request(`/api/sessions/${encodeURIComponent(editingSession.id)}/sale`, { method: "DELETE" });
          savedSession.sale = null;
        } else if (soldAmountText) {
          const existingSale = sessionSale(editingSession);
          savedSession.sale = await request(`/api/sessions/${encodeURIComponent(editingSession.id)}/sale`, {
            method: "PUT",
            headers: { "content-type": "application/json" },
            body: JSON.stringify({
              soldAt: existingSale?.soldAt || new Date().toISOString(),
              destination: existingSale?.destination || "Not recorded",
              currentTankValue: Math.max(0, Math.round(payload.catches.reduce((sum, item) => sum + Number(item.count || 0) * Number(item.price || 0), 0))),
              marketPercent: existingSale?.marketPercent ?? 100,
              distanceBonusPercent: existingSale?.distanceBonusPercent ?? 0,
              bargainBonusPercent: existingSale?.bargainBonusPercent ?? sessionBargainBonus(payload),
              finalAmount: Math.round(soldAmount),
            }),
          });
        }
      }
    }
    await fishingActivity.load();
    const savedIndex = state.sessions.findIndex(session => String(session.id) === String(savedSession.id));
    if (savedIndex >= 0) state.sessions[savedIndex] = savedSession;
    else state.sessions.unshift(savedSession);
    state.captureInProgress = false;
    state.editingSessionId = "";
    state.editingProfileDetached = false;
    clearCaptureReview();
    updateHaulEditPresentation();
    showToast(wasEditing ? "Haul updated." : "Haul saved to your private journal.");
    revealSavedHaul(savedSession);
    navigate("journal");
  } catch (error) {
    showToast(error.message, true);
  } finally {
    els.saveHaulButton.disabled = false;
    updateHaulEditPresentation();
  }
}

async function loadSessions() {
  const result = await request("/api/sessions");
  state.sessions = Array.isArray(result) ? result : Array.isArray(result.sessions) ? result.sessions : [];
  if (Array.isArray(result) || Array.isArray(result?.sessions)) window.FishEnjoyers?.sessionsLoaded();
  return state.sessions;
}

async function loadJournal() {
  await loadSessions();
  renderJournal();
}

function sessionCatches(session) {
  const catches = Array.isArray(session.catches) ? session.catches : Array.isArray(session.items) ? session.items : Array.isArray(session.fish) ? session.fish : [];
  return catches.map(item => {
    const catalog = state.fishById.get(Number(item.itemId)) || {};
    // An explicitly unknown saved price is not permission to reprice history.
    const price = Object.hasOwn(item, "price") ? item.price
      : Object.hasOwn(item, "unitPrice") ? item.unitPrice : catalog.price;
    return { ...item, itemId: Number(item.itemId), name: item.name || catalog.name || String(item.itemId), count: Number(item.count || 0), price: Number(price ?? 0), grade: item.grade || catalog.grade || "" };
  });
}

function isLegacyAggregateSession(session) {
  return session?.legacyAggregateOnly === true
    || Number(session?.legacy_aggregate_only) === 1
    || String(session?.verificationStatus || session?.verification_status || "").toLowerCase() === "legacy-aggregate-only"
    || String(session?.source || "").toLowerCase() === "legacy-v017";
}

function legacyReceivedSilver(session) {
  if (!isLegacyAggregateSession(session)) return null;
  const raw = session?.legacyReceivedSilver ?? session?.legacy_received_silver;
  if (raw == null || raw === "") return null;
  const value = Number(raw);
  return Number.isSafeInteger(value) && value >= 0 ? value : null;
}

function sessionTotal(session) {
  const catchTotal = sessionCatches(session).reduce((sum,item) => sum + item.count,0);
  if (catchTotal > 0 || !isLegacyAggregateSession(session)) return catchTotal;
  const aggregate = Number(session?.totalFish ?? session?.total_fish);
  return Number.isSafeInteger(aggregate) && aggregate >= 0 ? aggregate : 0;
}

function sessionValue(session) {
  // Legacy nonnullable storage records the known subtotal, not a complete estimate.
  // Presentation must use fishValueSummary so missing prices never become zero.
  return fishValueSummary(sessionCatches(session)).knownSubtotal;
}

function fishValueSummary(items) {
  let knownSubtotal = 0;
  let unknownFish = 0;
  for (const item of items) {
    const count = Number(item.count);
    if (!Number.isFinite(count) || count <= 0) continue;
    const price = Number(item.price);
    if (!Number.isFinite(price) || price <= 0) unknownFish += count;
    else knownSubtotal += count * price;
  }
  return { knownSubtotal, unknownFish, total: unknownFish ? null : knownSubtotal };
}

function fishValueDescription(value) {
  return value.total == null
    ? `${number(value.unknownFish)} fish without prices`
    : `${number(value.total)} silver`;
}

function silverOrUnknown(value) {
  return value == null ? "—" : silver(value);
}

function sessionBargainBonus(session) {
  return bargainBonusFromTradingLevel(
    session.tradingRank ?? session.trading_rank,
    session.tradingLevel ?? session.trading_level,
  );
}

function sessionSale(session) {
  return session?.sale && typeof session.sale === "object" ? session.sale : null;
}

function saleBargainBonus(session) {
  // A recorded sale is a historical observation, not the current profile setup.
  // Keep an explicit zero too: it can mean the player did not bargain.
  return sessionSale(session)?.bargainBonusPercent ?? sessionBargainBonus(session);
}

function saleProjection(tankValue, marketPercent, distanceBonusPercent, bargainBonusPercent) {
  const tank = Math.max(0, Number(tankValue) || 0);
  const market = Math.max(30, Math.min(130, Number(marketPercent) || 100));
  const distance = Math.max(0, Math.min(150, Number(distanceBonusPercent) || 0));
  const bargain = Math.max(0, Number(bargainBonusPercent) || 0);
  return Math.round(tank * (market / 100) * (1 + distance / 100) * (1 + bargain / 100));
}

function saleItemKey(item) {
  return String(item?.itemId ?? item?.item_id ?? item?.id ?? item?.name ?? "");
}

function saleItemBaseValue(item) {
  return fishValueSummary([item]).total;
}

function saleQuoteFor(offer, item) {
  const value = Number(offer?.quotes?.[saleItemKey(item)]);
  return offer?.quotes?.[saleItemKey(item)] != null && Number.isFinite(value) && value >= 30 && value <= 130 ? value : null;
}

function saleOfferTotal(session, offer, bargainBonus = saleBargainBonus(session)) {
  const items = sessionCatches(session);
  if (offer?.distance == null || fishValueSummary(items).total == null || items.some(item => saleQuoteFor(offer,item) == null)) return null;
  return items.reduce((sum, item) => (
    sum + saleProjection(saleItemBaseValue(item), saleQuoteFor(offer, item), offer?.distance, bargainBonus)
  ), 0);
}

function nodeWorld(node) {
  const world = node?.world || {};
  const x = finiteNumberOrNull(world.x ?? node?.worldX ?? node?.world_x);
  const z = finiteNumberOrNull(world.z ?? node?.worldZ ?? node?.world_z);
  return x != null && z != null ? { x, z } : null;
}

function pointToWorld(point) {
  const transform = state.map.worldTransform;
  const x = finiteNumberOrNull(point?.x);
  const y = finiteNumberOrNull(point?.y);
  if (!transform || x == null || y == null) return null;
  return {
    x: (transform.left + x * transform.sectorPerPixel) * transform.positionFactor,
    z: (transform.top - y * transform.sectorPerPixel) * transform.positionFactor,
  };
}

function namedSaleSpots() {
  const spotKey = (rgb, name) => `spot:${rgb}:${normalizeSearchText(name)}`;
  const spots = new Map(state.saleOriginReference.map(({rgb, name, x, z}) => {
    const key = spotKey(rgb, name);
    return [key, {key, name, rgb, world:{x,z}, live:false}];
  }));
  for (const zone of state.zones) {
    if (zone.zoneRole !== "named-table" || !usableFishingZone(zone)) continue;
    const world = pointToWorld(zone.center);
    if (!world) continue;
    const key = spotKey(zone.rgb, zone.name);
    spots.set(key, {key, name:zone.name, rgb:zone.rgb, world, live:true});
  }
  return [...spots.values()];
}

function sessionOriginWorld(session, spots = namedSaleSpots()) {
  const point = {
    x: session?.point?.x ?? session?.pointX ?? session?.point_x,
    y: session?.point?.y ?? session?.pointY ?? session?.point_y,
  };
  const exact = pointToWorld(point);
  if (exact) return { ...exact, exact: true };
  const savedZoneName = session?.zoneName || session?.zone_name || "";
  const savedPlace = session?.locationName || session?.location_name || savedZoneName;
  const rgb = normalizeRgb(session?.zoneRgb ?? session?.zone_rgb);
  const labels = new Set([savedPlace,savedZoneName].map(normalizeSearchText).filter(Boolean));
  const matchedSpots = spots.filter(spot => labels.has(normalizeSearchText(spot.name)));
  const matchedLabels = new Set(matchedSpots.map(spot => normalizeSearchText(spot.name)));
  if (matchedLabels.size > 1) return null;
  const live = matchedSpots.filter(spot => spot.live);
  const known = live.length ? live : matchedSpots;
  const table = known.length === 1 ? known[0] : known.find(spot => spot.rgb === rgb);
  if (table) return { ...table.world, exact: false, basis: "table-center" };
  if (known.length) return null;
  const wanted = normalizeSearchText(savedPlace);
  if (!wanted) return null;
  const matches = state.nodes.filter(entry => {
    const name = normalizeSearchText(entry.name || "");
    const label = normalizeSearchText(entry.displayName || entry.label);
    return name === wanted || label === wanted;
  });
  // A place mentioned inside a user label is not a verified trade origin.
  const world = matches.length === 1 ? nodeWorld(matches[0]) : null;
  return world ? { ...world, exact: false } : null;
}

function tradeDestinations() {
  const nameCounts = new Map();
  for (const node of state.nodes) nameCounts.set(node.name, (nameCounts.get(node.name) || 0) + 1);
  return state.nodes.filter(node => node.name && nodeWorld(node)).map(node => {
    const id = Number(node.waypointId ?? node.waypoint_id);
    const common = TRADE_WAYPOINT_IDS.includes(id);
    const name = nameCounts.get(node.name) > 1 && !common ? node.displayName || node.label : node.name;
    return {id, name:name || node.name, world:nodeWorld(node), common, nodeType:node.nodeType};
  });
}

function sellingTraderOptions(selectedName) {
  const choices = tradeDestinations();
  const option = name => `<option value="${escapeHtml(name)}"${name === selectedName ? " selected" : ""}>${escapeHtml(name)}</option>`;
  const retained = choices.some(trader => trader.name === selectedName) ? "" : option(selectedName);
  return retained + [
    ["Common destinations", choices.filter(trader => trader.common)],
    ["Map locations", choices.filter(trader => !trader.common)],
  ].map(([label, traders]) => `<optgroup label="${label}">${traders
    .sort((a,b) => a.name.localeCompare(b.name))
    .map(trader => option(trader.name)).join("")}</optgroup>`).join("");
}

function distanceBonusBetween(origin, destination) {
  if (!origin || !destination?.world) return null;
  const distance = Math.hypot(destination.world.x - origin.x, destination.world.z - origin.z);
  return Math.round(Math.min(150, distance / WORLD_UNITS_PER_DISTANCE_PERCENT) * 10) / 10;
}

function localDateTimeInput(value = new Date()) {
  const parts = localDateTimeParts(value);
  return parts.date && parts.time ? `${parts.date}T${parts.time}` : "";
}

function salePlannerSession() {
  return state.sessions.find(entry => String(entry.id) === state.salePlanner.sessionId);
}

function saleOffersFor(session, origin = sessionOriginWorld(session)) {
  const sale = sessionSale(session);
  const savedTraders = sale?.details?.traders
    ?? (sale?.destination ? [{name:sale.destination,distance:sale.distanceBonusPercent}] : []);
  const current = tradeDestinations().map(destination => ({
    name: destination.name,
    world: destination.world,
    distance: distanceBonusBetween(origin, destination),
    common:destination.common,
  })).sort((a,b) => Number(b.common) - Number(a.common) || (b.distance ?? -1) - (a.distance ?? -1));
  const byName = new Map(current.map(offer => [offer.name, offer]));
  for (const trader of savedTraders) {
    // Older records stored 0 when the route was unknown. Map data takes
    // precedence, including a real zero for a trader at the catch location.
    const historicalDistance = finiteNumberOrNull(trader.distance);
    byName.set(trader.name, {
      ...trader,
      world: byName.get(trader.name)?.world,
      distance: byName.get(trader.name)?.distance ?? (historicalDistance > 0 ? historicalDistance : null),
    });
  }
  return [...new Set([
    ...savedTraders.map(trader => trader.name),
    ...(session.saleTraders || []),
    ...current.map(trader => trader.name),
  ])].map(name => byName.get(name)).filter(Boolean);
}

function saleOriginStorageKey(session) {
  return `bsl-fish-sale-origin:${session.id}`;
}

function saleOriginChoices(spots) {
  const landmarks = state.nodes.flatMap(node => {
    const world = nodeWorld(node);
    const id = node.waypointId ?? node.waypoint_id;
    return world && id != null && node.name
      ? [{key:`node:${id}`,name:node.displayName || node.name,world}] : [];
  });
  return [
    {label:"Fishing spots", places:spots},
    {label:"Map landmarks", places:landmarks},
  ];
}

function salePicker(control, label, options, width) {
  return `<span class="sale-picker"${width ? ` style="--sale-picker-width:${width}px"` : ""}>
    <button type="button" class="sale-picker-button" data-sale-picker role="combobox"
      aria-label="${escapeHtml(label)}" aria-haspopup="listbox" aria-expanded="false">
      <span class="sale-picker-label"></span><span class="sale-picker-caret" aria-hidden="true"></span>
    </button>
    <select ${control} hidden aria-hidden="true" tabindex="-1">${options}</select>
  </span>`;
}

function syncSalePickerLabel(button, select) {
  $(".sale-picker-label", button).textContent = select.selectedOptions[0]?.textContent || "";
}

function focusSalePicker(selector) {
  const control = $(selector, els.saleTraders);
  if (!control) return;
  const button = control.matches("select") ? $("[data-sale-picker]", control.parentElement) : control;
  button?.focus();
}

let openSalePicker = null;
function dismissSalePicker(restoreFocus = false) {
  if (!openSalePicker) return;
  const {button, panel} = openSalePicker;
  openSalePicker = null;
  button.setAttribute("aria-expanded", "false");
  button.removeAttribute("aria-activedescendant");
  button.removeAttribute("aria-controls");
  panel.remove();
  if (restoreFocus) button.focus();
}

function positionSalePicker() {
  if (!openSalePicker) return;
  const {button,panel} = openSalePicker;
  const modal = openSalePicker.host;
  const bounds = modal.getBoundingClientRect();
  const trigger = button.getBoundingClientRect();
  const scaleX = bounds.width / modal.offsetWidth;
  const scaleY = bounds.height / modal.offsetHeight;
  if (!button.isConnected || !button.getClientRects().length || !scaleX || !scaleY || trigger.bottom <= bounds.top
      || trigger.top >= bounds.bottom) {
    dismissSalePicker();
    return;
  }
  const inset = 5;
  const gap = 4;
  panel.style.minWidth = Math.min(Math.max(openSalePicker.search ? 240 : 0, trigger.width / scaleX), modal.clientWidth - 2 * inset) + "px";
  panel.style.maxWidth = Math.min(328, modal.clientWidth - 2 * inset) + "px";
  panel.style.maxHeight = "262px";
  const below = bounds.bottom - inset - trigger.bottom - gap;
  const above = trigger.top - gap - bounds.top - inset;
  const opensAbove = panel.getBoundingClientRect().height > below && above > below;
  panel.style.maxHeight = Math.min(262, Math.max(0, opensAbove ? above : below) / scaleY) + "px";
  const size = panel.getBoundingClientRect();
  const left = Math.max(bounds.left + inset, Math.min(trigger.left, bounds.right - inset - size.width));
  const top = opensAbove ? trigger.top - gap - size.height : trigger.bottom + gap;
  panel.style.left = ((left - bounds.left) / scaleX - modal.clientLeft + modal.scrollLeft) + "px";
  panel.style.top = ((top - bounds.top) / scaleY - modal.clientTop + modal.scrollTop) + "px";
}

function highlightSalePicker(index) {
  const picker = openSalePicker;
  picker.index = Math.max(0, Math.min(picker.rows.length - 1, index));
  for (const row of picker.allRows) row.classList.remove("is-current");
  const row = picker.rows[picker.index];
  const control = picker.search || picker.button;
  if (!row) {
    control.removeAttribute("aria-activedescendant");
    return;
  }
  row.classList.add("is-current");
  control.setAttribute("aria-activedescendant", row.id);
  const bounds = picker.list.getBoundingClientRect();
  const item = row.getBoundingClientRect();
  const scale = bounds.height / picker.list.clientHeight || 1;
  if (item.top < bounds.top) picker.list.scrollTop += (item.top - bounds.top) / scale;
  else if (item.bottom > bounds.bottom) picker.list.scrollTop += (item.bottom - bounds.bottom) / scale;
}

function selectSalePickerOption(index) {
  const picker = openSalePicker;
  const row = picker?.rows[index];
  if (!row) return;
  const {button, select} = picker;
  const changed = select.value !== row.dataset.option;
  select.value = row.dataset.option;
  syncSalePickerLabel(button, select);
  dismissSalePicker(true);
  if (changed) select.dispatchEvent(new Event("change", {bubbles:true}));
}

function showSalePicker(button) {
  if (button.disabled || (button.closest("#saleModal") && state.salePlanner.saving)) return;
  if (openSalePicker?.button === button) {
    dismissSalePicker(true);
    return;
  }
  dismissSalePicker();
  const select = $("select", button.parentElement);
  const panel = document.createElement("div");
  panel.className = "sale-picker-panel";
  panel.id = "salePickerOptions";
  const list = document.createElement("div");
  list.className = "sale-picker-list";
  list.id = "salePickerList";
  list.setAttribute("role", "listbox");
  list.setAttribute("aria-label", button.getAttribute("aria-label"));
  let search = null;
  if (select.matches("[data-trader], [data-sale-origin]")) {
    search = document.createElement("input");
    search.type = "search";
    search.className = "sale-picker-search";
    search.placeholder = select.matches("[data-trader]") ? "Search trader locations" : "Search fishing locations";
    search.setAttribute("aria-label", search.placeholder);
    search.setAttribute("role", "combobox");
    search.setAttribute("aria-autocomplete", "list");
    search.setAttribute("aria-controls", list.id);
    search.setAttribute("aria-expanded", "true");
    search.autocomplete = "off";
    panel.append(search);
  }
  const rows = [];
  function addOption(option, parent) {
    if (option.disabled) return;
    const row = document.createElement("div");
    row.id = "salePickerOption" + rows.length;
    row.className = "sale-picker-option";
    row.dataset.option = option.value;
    row.textContent = option.textContent.trim();
    row.setAttribute("role", "option");
    row.setAttribute("aria-selected", String(option.selected));
    parent.append(row);
    rows.push(row);
  }
  for (const child of select.children) {
    if (child.tagName === "OPTION") addOption(child, list);
    else if (!child.disabled) {
      const group = document.createElement("div");
      group.setAttribute("role", "group");
      group.setAttribute("aria-label", child.label);
      const heading = document.createElement("div");
      heading.className = "sale-picker-group";
      heading.setAttribute("aria-hidden", "true");
      heading.textContent = child.label;
      group.append(heading);
      for (const option of child.children) addOption(option, group);
      list.append(group);
    }
  }
  if (!rows.length) return;
  panel.append(list);
  const empty = document.createElement("div");
  empty.className = "sale-picker-empty";
  empty.textContent = "No matching locations";
  empty.setAttribute("role", "status");
  empty.hidden = true;
  panel.append(empty);
  const host = button.closest("#saleModal") || els["page-map"];
  openSalePicker = {button, select, panel, list, search, host, allRows:rows, rows, index:0, query:"", typedAt:0};
  button.setAttribute("aria-expanded", "true");
  button.setAttribute("aria-controls", list.id);
  panel.addEventListener("click", event => {
    const option = event.target.closest(".sale-picker-option");
    if (option) selectSalePickerOption(openSalePicker.rows.indexOf(option));
  });
  if (search) {
    search.addEventListener("input", () => {
      const query = normalizeSearchText(search.value);
      for (const row of rows) row.hidden = !normalizeSearchText(row.textContent).includes(query);
      for (const group of list.querySelectorAll('[role="group"]')) {
        group.hidden = ![...group.querySelectorAll(".sale-picker-option")].some(row => !row.hidden);
      }
      openSalePicker.rows = rows.filter(row => !row.hidden);
      empty.hidden = Boolean(openSalePicker.rows.length);
      highlightSalePicker(0);
      positionSalePicker();
    });
    search.addEventListener("keydown", handleSalePickerKey);
  }
  host.append(panel);
  (search || button).focus({preventScroll:true});
  positionSalePicker();
  if (openSalePicker) highlightSalePicker(rows.findIndex(row => row.getAttribute("aria-selected") === "true"));
}

function handleSalePickerKey(event) {
  const picker = openSalePicker;
  const searching = event.target === picker?.search;
  const button = searching ? picker.button : event.target.closest("[data-sale-picker]");
  if (!button) return;
  const key = event.key;
  if (!picker || picker.button !== button) {
    if (key === "ArrowDown" || key === "ArrowUp") {
      event.preventDefault();
      showSalePicker(button);
    }
    return;
  }
  if (key === "Tab") {
    dismissSalePicker();
    return;
  }
  if (key === "Enter" || (key === " " && !searching)) {
    event.preventDefault();
    selectSalePickerOption(picker.index);
    return;
  }
  const positions = {ArrowDown:picker.index + 1, ArrowUp:picker.index - 1, Home:0, End:picker.rows.length - 1};
  if (Object.hasOwn(positions, key) && !(searching && (key === "Home" || key === "End"))) {
    event.preventDefault();
    highlightSalePicker(positions[key]);
  } else if (!searching && key.length === 1 && !event.ctrlKey && !event.metaKey && !event.altKey) {
    const now = Date.now();
    picker.query = (now - picker.typedAt < 600 ? picker.query : "") + key.toLowerCase();
    picker.typedAt = now;
    const match = picker.rows.findIndex(row => row.textContent.toLowerCase().startsWith(picker.query));
    if (match >= 0) highlightSalePicker(match);
  }
}

function saleOriginControl(planner) {
  if (!planner.originChoices) return "";
  const groups = planner.originChoices.map(({label, places}) =>
    `<optgroup label="${label}">${[...places].sort((a,b) => a.name.localeCompare(b.name))
      .map(place => `<option value="${escapeHtml(place.key)}"${place.key === planner.manualOrigin ? " selected" : ""}>${escapeHtml(place.name)}</option>`)
      .join("")}</optgroup>`).join("");
  return `<div class="sale-origin-control"><span class="compare-label">Catch location</span>
    ${salePicker("data-sale-origin","Catch location",`<option value="">Choose catch location</option>${groups}`,265)}</div>`;
}

function changeSaleOrigin(key) {
  const session = salePlannerSession();
  const planner = state.salePlanner;
  if (!session || !planner.originChoices || planner.saving) return;
  const place = planner.originChoices.flatMap(group => group.places).find(entry => entry.key === key);
  planner.manualOrigin = place?.key || "";
  planner.travelOrigin = place?.world ?? null;
  try {
    if (place) window.localStorage?.setItem(saleOriginStorageKey(session), place.key);
    else window.localStorage?.removeItem(saleOriginStorageKey(session));
  } catch { /* The current estimate still works when storage is unavailable. */ }
  planner.availableOffers = saleOffersFor(session, place?.world ?? null);
  const byName = new Map(planner.availableOffers.map(offer => [offer.name,offer]));
  planner.offers = planner.offers.map(offer => byName.get(offer.name) || offer);
  for (const [key,route] of planner.picks) planner.picks.set(key,{...route,distance:byName.get(route.trader)?.distance ?? null});
  renderSaleOffers();
  focusSalePicker("[data-sale-origin]");
}

function openSalePlanner(id) {
  const session = state.sessions.find(entry => String(entry.id) === String(id));
  if (!session) return;
  if (isLegacyAggregateSession(session)) {
    showToast("Imported v0.1.7 aggregate hauls cannot be recalculated or sold again.", true);
    return;
  }
  const existing = sessionSale(session);
  const saved = existing?.details;
  const spots = namedSaleSpots();
  const mapped = sessionOriginWorld(session, spots);
  const originChoices = mapped ? null : saleOriginChoices(spots);
  let storedOrigin = "";
  if (originChoices) {
    try { storedOrigin = window.localStorage?.getItem(saleOriginStorageKey(session)) || ""; }
    catch { /* A catch location can still be chosen for this estimate. */ }
  }
  const chosen = originChoices?.flatMap(group => group.places).find(place => place.key === storedOrigin);
  const availableOffers = saleOffersFor(session, mapped || chosen?.world || null);
  const offers = availableOffers.slice(0, 3);
  if (!offers.length) {
    showToast("Selling-destination map data is unavailable.", true);
    return;
  }
  const items = sessionCatches(session);
  const quotes = new Map(offers.map(offer => [offer.name,{}]));
  const soldAt = new Date(existing?.soldAt || Date.now());
  const local = localDateTimeInput(soldAt);
  state.salePlanner = {
    sessionId: String(session.id),
    travelOrigin: mapped || chosen?.world || null,
    originChoices,
    manualOrigin: chosen?.key || "",
    availableOffers,
    offers,
    quotes,
    picks: new Map(items.flatMap(item => {
      const key = saleItemKey(item), route = saved?.routes?.[key];
      if (route) return [[key,{...route}]];
      const trader = saved?.traders?.[saved?.picks?.[key]];
      if (!trader) return [];
      const percentage = trader.quotes?.[key];
      return [[key,{trader:trader.name,distance:trader.distance,
        ...(percentage != null && percentage !== 100 ? {percentage} : {}),
        ...(saved.channel ? {channel:saved.channel} : {})}]];
    })),
    planMode: existing ? "manual" : "convenient", showAllOffers: false,
    date: local.slice(0, 10),
    month: local.slice(0, 7),
    hour: soldAt.getHours(),
    minute: soldAt.getMinutes(),
    mode: "hours",
    originalTime: local,
    originalSoldAt: soldAt.toISOString(),
    handDegrees: soldAt.getHours() % 12 * 30,
  };
  if (existing) state.salePlanner.savedPicks = new Map(state.salePlanner.picks);
  els.saleFinalAmount.value = existing?.finalAmount != null && saved?.kind !== "estimated"
    ? number(existing.finalAmount) : "";
  els.saleDelete.classList.toggle("is-hidden", !existing);
  state.salePlanner.returnFocus = document.activeElement;
  renderSaleOffers();
  renderSaleClock();
  els.saleBackdrop.classList.remove("is-hidden");
  els.saleBackdrop.setAttribute("aria-hidden", "false");
  els.saleModal.scrollTop = 0;
  els.saleClose.focus();
  initializeSaleMarket(existing);
}

function closeSalePlanner() {
  const planner = state.salePlanner;
  if (planner.saving) return;
  dismissSalePicker();
  cancelSaleDial?.();
  els.saleBackdrop.classList.add("is-hidden");
  els.saleBackdrop.setAttribute("aria-hidden", "true");
  state.salePlanner = { sessionId: "" };
  planner.returnFocus?.focus();
}

function saleQuoteForSlot(item, slot) {
  const planner = state.salePlanner;
  return saleQuoteFor({quotes:planner.quotes.get(planner.offers[slot].name)}, item);
}

function saleRouteKey(route) {
  return route ? saleMarketKey(route.channel) + "|" + route.trader : "";
}

function saleRouteAmount(item, route, bargain = saleBargainBonus(salePlannerSession())) {
  const base = saleItemBaseValue(item);
  return base == null || route?.distance == null || route?.percentage == null ? null
    : saleProjection(base, route.percentage, route.distance, bargain);
}

function saleCandidateRoutes(item) {
  const planner = state.salePlanner, key = saleItemKey(item), routes = [];
  const offers = new Map((planner.availableOffers ?? planner.offers).map(offer => [offer.name.toLowerCase(),offer]));
  for (const [group,records] of planner.market?.records || []) {
    const region = group.slice(0,group.indexOf(":"));
    if (region !== planner.market.region) continue;
    for (const record of records) {
      const offer = offers.get(record.trader.toLowerCase());
      if (String(record.itemId) !== key || record.percentage == null || !offer) continue;
      routes.push({trader:offer.name,distance:offer.distance,percentage:record.percentage,
        channel:{region,group:record.group || group.slice(group.indexOf(":")+1),channel:record.channel},
        observedAt:record.observedAt});
    }
  }
  // Saved sales retain their own prices, even after the active round is reset.
  const saved = planner.savedPicks?.get(key) ?? planner.picks.get(key);
  if (saved?.percentage != null && (!saved.channel || saved.channel.region === planner.market?.region)
      && !routes.some(route => saleRouteKey(route) === saleRouteKey(saved))) {
    const records = saved.channel && planner.market?.records?.get(saleMarketGroup(saved.channel));
    const superseded = records?.some(record => record.channel === saved.channel.channel &&
      record.trader.toLowerCase() === saved.trader.toLowerCase() && String(record.itemId) === key);
    if (!superseded) routes.push(saved);
  }
  const active = planner.planMarket || saleMarketKey(saleMarket(planner.market));
  return routes.sort((a,b) => (saleRouteAmount(item,b) ?? -1) - (saleRouteAmount(item,a) ?? -1)
    || Number(saleMarketKey(b.channel) === active) - Number(saleMarketKey(a.channel) === active)
    || a.trader.localeCompare(b.trader) || (a.channel?.channel ?? 0) - (b.channel?.channel ?? 0));
}

function convenientSaleStops(routes, planner) {
  const remaining = new Set(routes.keys()), visited = new Set(), assignedChannel = new Map();
  const places = new Map((planner.availableOffers ?? planner.offers).map(offer => [offer.name, offer.world]));
  let position = planner.travelOrigin, currentChannel = null;
  while (remaining.size) {
    const stops = new Map(), channels = new Map();
    for (const key of remaining) {
      for (const {route, amount} of routes.get(key)) {
        const channel = saleMarketKey(route.channel), id = saleRouteKey(route);
        if (!channels.has(channel)) channels.set(channel, new Set());
        channels.get(channel).add(key);
        if (!stops.has(id)) {
          const world = places.get(route.trader);
          const travel = position && world ? Math.hypot(position.x-world.x, position.z-world.z) : null;
          stops.set(id, {id, channel, world, travel, fish:new Map(), total:0});
        }
        const stop = stops.get(id);
        if (!stop.fish.has(key)) {
          stop.fish.set(key, route);
          stop.total += amount;
        }
      }
    }
    const candidates = [...stops.values()];
    const useTravel = candidates.every(stop => stop.travel != null);
    candidates.sort((a,b) => Number(b.channel === currentChannel) - Number(a.channel === currentChannel)
      || channels.get(b.channel).size - channels.get(a.channel).size
      || b.fish.size - a.fish.size
      || (useTravel ? a.travel - b.travel : 0)
      || b.total - a.total
      || Number(b.channel === planner.planMarket) - Number(a.channel === planner.planMarket)
      || a.id.localeCompare(b.id));
    const stop = candidates[0];
    visited.add(stop.id);
    currentChannel = stop.channel;
    position = stop.world;
    for (const key of stop.fish.keys()) {
      remaining.delete(key);
      assignedChannel.set(key, stop.channel);
    }
  }
  return {visited, assignedChannel};
}

function compareSalePlans(items) {
  const planner = state.salePlanner;
  const profit = {picks:new Map(), total:0}, convenient = {picks:new Map(), total:0};
  const routes = new Map();
  for (const item of items) {
    const offers = saleCandidateRoutes(item).map(route => ({route, amount:saleRouteAmount(item, route)}))
      .filter(offer => offer.amount != null);
    if (!offers.length) continue;
    const key = saleItemKey(item), best = offers[0];
    profit.picks.set(key, best.route);
    profit.total += best.amount;
    routes.set(key, offers.filter(offer => offer.amount >= best.amount * .85));
  }
  const stops = convenientSaleStops(routes, planner);
  for (const [key, offers] of routes) {
    const choice = offers.find(({route}) => saleMarketKey(route.channel) === stops.assignedChannel.get(key)
      && stops.visited.has(saleRouteKey(route)));
    convenient.picks.set(key, choice.route);
    convenient.total += choice.amount;
  }
  return {convenient, profit};
}

function applySalePlan(items) {
  const planner = state.salePlanner, plans = compareSalePlans(items);
  if (plans[planner.planMode]) planner.picks = plans[planner.planMode].picks;
  return plans;
}

function saleAmounts(session, items) {
  const planner = state.salePlanner;
  const base = fishValueSummary(items).total, bargain = saleBargainBonus(session);
  if (base == null) return {base, offer:null, distance:null, bargain:null, total:null, bargainRate:bargain, missing:"Fish prices unavailable"};
  let offer = 0, travelled = 0, total = 0, missing = 0, distanceKnown = true;
  for (const item of items) {
    const route = planner.picks.get(saleItemKey(item)), value = saleItemBaseValue(item);
    if (route?.percentage == null) { missing++; continue; }
    offer += saleProjection(value,route.percentage,0,0);
    if (route.distance == null) { distanceKnown = false; continue; }
    travelled += saleProjection(value,route.percentage,route.distance,0);
    total += saleProjection(value,route.percentage,route.distance,bargain);
  }
  if (missing) return {base,offer:null,distance:null,bargain:null,total:null,bargainRate:bargain,missing:`Choose an offer for ${missing} ${missing === 1 ? "fish" : "fish types"}`};
  if (!distanceKnown) return {base,offer,distance:null,bargain:null,total:null,bargainRate:bargain,missing:"Distance unavailable"};
  return {base,offer,distance:travelled-offer,bargain:total-travelled,total,bargainRate:bargain};
}

function saleMarket(view) {
  if (!view?.region || !view.group || !view.channel) return null;
  return {region:view.region, group:view.group, channel:view.channel};
}

function saleMarketGroup({region, group}) {
  return region + ":" + group.toLowerCase();
}

function saleMarketKey(market) {
  return market ? saleMarketGroup(market) + ":" + market.channel : "";
}

function initializeSaleMarket(existing) {
  const settings = state.saleChannelSettings;
  if (!settings) return;
  const planner = state.salePlanner;
  const saved = existing ? existing.details?.channel : settings.selection;
  const currentGroup = saved || settings.selection || {};
  const view = {
    region:currentGroup.region || "", group:currentGroup.group || "",
    channel:saved?.channel ?? null, custom:false, loading:false,
    quotesByMarket:new Map(), lookups:new Map(), records:new Map(),
  };
  planner.market = view;
  if (existing?.details) {
    const add = (channel,trader,itemId,percentage) => {
      if (!channel || percentage == null) return;
      const key = saleMarketGroup(channel), records = view.records.get(key) || [];
      records.push({channel:channel.channel,group:channel.group,trader,itemId,percentage,observedAt:existing.soldAt});
      view.records.set(key,records);
    };
    if (existing.details.routes) {
      for (const [key,route] of Object.entries(existing.details.routes)) add(route.channel,route.trader,key,route.percentage);
    } else {
      for (const [key,route] of planner.picks) add(route.channel,route.trader,key,route.percentage);
    }
  }
  selectSaleMarket(view.channel);
}

function saleChannelControls(planner, session) {
  const view = planner.market;
  if (!view) return "";
  const settings = state.saleChannelSettings;
  const option = (name,selected) => `<option${name === selected ? " selected" : ""}>${escapeHtml(name)}</option>`;
  const knownGroup = Object.hasOwn(settings.groups, view.group);
  const custom = view.custom || Boolean(view.group && !knownGroup);
  const choices = Array.from({length:knownGroup ? settings.groups[view.group] : 6}, (_,i) => i+1);
  const active = saleMarket(view);
  const pinned = active && settings.pins.some(pin => saleMarketKey(pin) === saleMarketKey(active));
  const chosenOrigin = planner.originChoices?.flatMap(origin => origin.places)
    .find(origin => origin.key === planner.manualOrigin);
  const catchName = chosenOrigin?.name || session.locationName || session.zoneName;
  return `<div class="sale-channel-context">
    <div class="sale-channel-catch">${locationSuggestionIcon()}<span>
      <span class="sale-channel-label">Catch location</span><strong>${escapeHtml(catchName || "Unknown")}</strong></span></div>
    <div class="sale-channel-controls">
      ${salePicker("data-sale-region","Region",`<option value="">Region</option>${["EU","NA"].map(name=>option(name,view.region)).join("")}`)}
      ${salePicker("data-sale-group","Server group",`<option value="">Server group</option>
        ${Object.keys(settings.groups).map(name=>option(name,view.group)).join("")}
        <option value="other"${custom ? " selected" : ""}>Other…</option>`)}
      ${custom ? `<input type="text" data-sale-custom-group aria-label="Other server group" placeholder="Server group" maxlength="32" value="${escapeHtml(view.group)}">` : ""}
      <div class="sale-channel-row" role="group" aria-label="Channel">
        <span class="sale-channel-label">Channel</span>${choices.map(i => `<button type="button" data-sale-channel="${i}"
          aria-label="${escapeHtml(view.group || "Channel")} ${i}" aria-pressed="${i === view.channel}">${i}</button>`).join("")}
      </div>
      ${active ? `<button type="button" class="sale-channel-pin" data-pin-sale-channel
        aria-label="${pinned ? "Unpin" : "Pin"} ${escapeHtml(active.group)} ${active.channel}" aria-pressed="${Boolean(pinned)}">${pinned ? "★" : "☆"}</button>` : ""}
    </div>
  </div>`;
}

function refreshSaleChannelNote() {
  const planner = state.salePlanner;
  const view = planner.market;
  const note = $(".sale-channel-note", els.saleTraders);
  if (!view || !note) return;
  const market = saleMarket(view);
  const group = view.region && view.group ? saleMarketGroup(view) : "";
  const records = view.records.get(group) || [];
  for (const button of $$("[data-sale-channel]", els.saleTraders)) {
    const channel = Number(button.dataset.saleChannel);
    button.toggleAttribute("data-checked", records.some(record => record.channel === channel && record.percentage != null));
    button.toggleAttribute("data-pinned", state.saleChannelSettings.pins.some(pin =>
      saleMarketGroup(pin) === group && pin.channel === channel));
  }
  if (!market) {
    note.textContent = !view.region || !view.group ? "Choose a region and server group" : "Choose a channel to save quotes";
    return;
  }
  const session = salePlannerSession();
  const checked = records.filter(record => record.percentage != null && record.channel === market.channel && planner.quotes.get(record.trader)?.[record.itemId] === record.percentage)
    .map(record => record.observedAt).sort().at(-1);
  const items = sessionCatches(session);
  const comparison = planner.offers.slice(0,2).map(offer => {
    const quotes = planner.quotes.get(offer.name) || {};
    return {name:offer.name, total:items.every(item => Number.isFinite(quotes[saleItemKey(item)]))
      ? saleOfferTotal(session,{...offer,quotes}) : null};
  });
  const [first,second] = comparison;
  const delta = first?.total != null && second?.total != null ? first.total - second.total : 0;
  const [more,less] = delta >= 0 ? comparison : [second,first];
  const missing = planner.offers.some(offer => items.some(item =>
    !Number.isFinite(planner.quotes.get(offer.name)?.[saleItemKey(item)])));
  const status = view.loading ? "Loading quotes…" : checked
    ? "Last quote " + formatDate(checked) : "Enter the prices you checked";
  note.innerHTML = `<span>${escapeHtml(status)}</span>${checked && missing ? "<span>Blank prices are left out</span>" : ""}${delta
    ? `<strong>${escapeHtml(more.name)} +${saleCompact.format(Math.abs(delta))}</strong><span>compared with ${escapeHtml(less.name)} for the haul</span>` : ""}`;
}

let saleChannelWrites = Promise.resolve();
function writeSaleChannelSettings(payload) {
  saleChannelWrites = saleChannelWrites.then(async () => {
    state.saleChannelSettings = await request("/api/sale-channels", {
      method:"PUT",headers:{"content-type":"application/json"},body:JSON.stringify(payload),
    });
    const view = state.salePlanner.market;
    if (!view || !("pinned" in payload)) return;
    const current = saleMarket(view);
    const pin = $("[data-pin-sale-channel]", els.saleTraders);
    if (pin && saleMarketKey(current) === saleMarketKey(payload.channel)) {
      pin.textContent = payload.pinned ? "★" : "☆";
      pin.setAttribute("aria-pressed", String(payload.pinned));
      pin.setAttribute("aria-label", `${payload.pinned ? "Unpin" : "Pin"} ${current.group} ${current.channel}`);
    }
    refreshSaleChannelNote();
  }).catch(error => showToast(error.message,true));
}

function toggleSaleChannelPin() {
  const channel = saleMarket(state.salePlanner.market);
  if (!channel || state.salePlanner.saving) return;
  const pinned = state.saleChannelSettings.pins.some(pin => saleMarketKey(pin) === saleMarketKey(channel));
  writeSaleChannelSettings({channel,pinned:!pinned});
}

function changeSaleChannelField(field) {
  const view = state.salePlanner.market;
  if (!view || state.salePlanner.saving) return;
  let focus = "[data-sale-region]";
  if (field.matches(focus)) {
    view.region = field.value;
    state.salePlanner.planMarket = "";
  } else if (field.matches("[data-sale-group]")) {
    view.custom = field.value === "other";
    view.group = view.custom ? "" : field.value;
    focus = view.custom ? "[data-sale-custom-group]" : "[data-sale-group]";
  } else if (field.matches("[data-sale-custom-group]")) {
    const group = field.value.trim().replace(/\s+/g," ");
    if (group === view.group) return;
    if (group && !/^[a-z][a-z0-9 '.-]{0,31}$/i.test(group)) {
      showToast("Enter a valid server group.",true);
      field.value = view.group;
      return;
    }
    view.group = Object.keys(state.saleChannelSettings.groups)
      .find(name => name.toLowerCase() === group.toLowerCase()) || group;
    view.custom = !Object.hasOwn(state.saleChannelSettings.groups,view.group);
    focus = view.custom ? "[data-sale-custom-group]" : "[data-sale-group]";
  } else return;
  selectSaleMarket(null);
  focusSalePicker(focus);
}

function saleQuoteEndpoint(planner) {
  return `/api/sessions/${encodeURIComponent(planner.sessionId)}/sale-quotes`;
}

async function selectSaleMarket(channel, remember = false) {
  const planner = state.salePlanner;
  const view = planner.market;
  if (!view || planner.saving) return;
  if (remember && (!view.region || !view.group)) {
    const selector = !view.region ? "[data-sale-region]" : "[data-sale-group]";
    const control = $(selector,els.saleTraders);
    if (view.region && view.custom) focusSalePicker("[data-sale-custom-group]");
    else showSalePicker($("[data-sale-picker]",control.parentElement));
    return;
  }
  view.channel = channel;
  const market = saleMarket(view);
  const key = saleMarketKey(market);
  if (key && !planner.planMarket) planner.planMarket = key;
  const groupKey = view.region && view.group ? saleMarketGroup(view) : "";
  const draft = view.quotesByMarket.get(key);
  const emptyQuotes = () => new Map(planner.availableOffers.map(({name}) => [name,{}]));
  planner.quotes = draft || emptyQuotes();
  for (const {name} of planner.offers) {
    if (!planner.quotes.has(name)) planner.quotes.set(name,{});
  }
  view.loading = Boolean(market && !draft && !view.records.has(groupKey));
  renderSaleOffers();
  if (remember && market) {
    writeSaleChannelSettings({selection:market});
    $(`[data-sale-channel="${market.channel}"]`,els.saleTraders)?.focus();
  }
  if (!groupKey) return;

  function applyRecords() {
    if (state.salePlanner !== planner || view.channel !== channel || saleMarketGroup(view) !== groupKey) return;
    const known = view.records.get(groupKey);
    if (market && !draft && known) {
      const matches = new Map(planner.availableOffers.map(({name}) => [name.toLowerCase(),name]));
      for (const record of known) {
        const name = matches.get(record.trader.toLowerCase());
        if (name && record.channel === market.channel && record.percentage != null) planner.quotes.get(name)[record.itemId] = record.percentage;
      }
      view.quotesByMarket.set(key, planner.quotes);
    }
    view.loading = false;
    const focus = document.activeElement?.dataset?.saleChannel;
    if (market && !draft) renderSaleOffers();
    else {
      if (!market && known) updateSaleDecisionTotals();
      refreshSaleChannelNote();
    }
    if (focus && Number(focus) === channel) $(`[data-sale-channel="${focus}"]`,els.saleTraders)?.focus();
  }

  if (view.records.has(groupKey)) {
    applyRecords();
    return;
  }
  if (!view.lookups.has(groupKey)) {
    const query = new URLSearchParams({region:view.region,group:view.group});
    const lookup = saleQuoteWrites.catch(() => {}).then(() => request(saleQuoteEndpoint(planner) + "?" + query))
      .then(({quotes}) => view.records.set(groupKey,quotes))
      .finally(() => view.lookups.delete(groupKey));
    view.lookups.set(groupKey, lookup);
  }
  try { await view.lookups.get(groupKey); }
  catch (error) { if (state.salePlanner === planner && saleMarketGroup(view) === groupKey) showToast(error.message,true); }
  applyRecords();
}

let saleQuoteWrites = Promise.resolve();
function updateSaleQuoteRecord(planner, channel, trader, itemId, percentage, observedAt) {
  const group = saleMarketGroup(channel), records = planner.market.records.get(group) || [];
  const previous = records.findIndex(record => record.channel === channel.channel && record.trader === trader && String(record.itemId) === String(itemId));
  const record = {channel:channel.channel,group:channel.group,trader,itemId,percentage,observedAt};
  if (previous >= 0) records[previous] = record; else records.push(record);
  planner.market.records.set(group,records);
}

function recordSaleQuoteObservation(event) {
  const field = event.target.closest("[data-quote]");
  const planner = state.salePlanner, channel = saleMarket(planner.market);
  if (!field?.dataset.quoteEdited || !channel || planner.saving) return;
  delete field.dataset.quoteEdited;
  const trader = planner.offers[Number(field.dataset.quote)]?.name;
  if (!trader) return;
  const percentage = planner.quotes.get(trader)?.[field.dataset.item] ?? null;
  const payload = {id:crypto.randomUUID(),channel,trader,itemId:Number(field.dataset.item),percentage};
  saleQuoteWrites = saleQuoteWrites.catch(() => {}).then(async () => {
    try {
      const {observedAt} = await request(saleQuoteEndpoint(planner), {
        method:"PUT",headers:{"content-type":"application/json"},body:JSON.stringify(payload),
      });
      const record = planner.market.records.get(saleMarketGroup(channel))?.find(record =>
        record.trader === trader && record.channel === channel.channel && String(record.itemId) === field.dataset.item);
      if (record?.percentage === percentage) record.observedAt = observedAt;
      planner.quoteFailures?.delete(saleMarketKey(channel) + "|" + trader + "|" + payload.itemId);
      if (state.salePlanner === planner) refreshSaleChannelNote();
    } catch (error) {
      (planner.quoteFailures ??= new Set()).add(saleMarketKey(channel) + "|" + trader + "|" + payload.itemId);
      showToast("Could not save that price. Enter it again.",true); throw error;
    }
  });
  // Keep errors handled while retaining failure for the save barrier.
  saleQuoteWrites.catch(() => {});
}

const saleCompact = new Intl.NumberFormat("en-GB", {notation:"compact", maximumFractionDigits:2});
const saleQuoteDisplay = new Intl.NumberFormat("de-DE", {maximumFractionDigits:1});

function renderSaleOffers() {
  const session = salePlannerSession();
  if (!session) return;
  const planner = state.salePlanner, {offers} = planner;
  dismissSalePicker();
  els.saleTraders.innerHTML = `${saleChannelControls(planner,session)}<span class="compare-label">Compare</span>${offers.map(({name},slot) =>
    salePicker(`data-trader="${slot}"`, `Trader ${slot+1}`, sellingTraderOptions(name),
      Math.max(83, Math.min(224, 33 + name.length * 7.5)))).join("")}
    ${planner.market ? '<div class="sale-channel-note"></div>' : ""}${saleOriginControl(planner)}
    <div class="sale-plan-toolbar"><div role="group" aria-label="Sale plan" class="sale-plan-modes">
      ${[["convenient","Convenient"],["profit","Most profit"]].map(([key,label]) => `<button type="button" data-sale-plan="${key}" aria-pressed="false"><span>${label}</span>
        <span class="sale-plan-value">${saleIcons.silver}<strong>—</strong></span></button>`).join("")}
    </div><button type="button" data-sale-all-offers aria-expanded="false">All offers</button></div>`;
  for (const button of $$("[data-sale-picker]", els.saleTraders)) {
    syncSalePickerLabel(button,$("select",button.parentElement));
  }
  const items = sessionCatches(session).filter(item => item.count > 0);
  els.saleOffers.innerHTML = items.map(item => {
    const key = escapeHtml(saleItemKey(item));
    return `<article class="surface fish-card">
      <div class="fish-info"><img class="fish-icon" src="/icon/${item.itemId}.webp" alt="">
        <span><strong>${escapeHtml(item.name)}</strong><small>${number(item.count)} × ${item.price > 0 ? saleCompact.format(item.price) + " silver" : "price unknown"}</small></span>
    </div><div class="sale-fish-route" data-route-summary="${key}"></div>${offers.map(({name},slot) => {
      const value = saleQuoteFieldValue(item,slot);
      return `<div class="offer" data-offer="${key}:${slot}">
        <span class="inline-trader">${escapeHtml(name)}</span>
        <label class="quote-field"><input type="text" inputmode="decimal"${planner.market?.loading || !saleMarket(planner.market) ? " disabled" : ""}
          data-quote="${slot}" data-item="${key}" value="${value}" placeholder="—"
          aria-label="${escapeHtml(item.name)} quotation at ${escapeHtml(name)}">%</label>
        <button type="button" data-pick="${slot}" data-item="${key}" aria-pressed="false"></button>
      </div>`;
    }).join("")}<div class="sale-all-routes" data-route-options="${key}" hidden></div></article>`;
  }).join("");
  updateSaleDecisionTotals();
  if (planner.market) refreshSaleChannelNote();
}

function changeSaleTrader(event) {
  const target = event.target.closest("[data-trader]");
  const session = salePlannerSession();
  if (!target || !session || state.salePlanner.saving) return;
  const planner = state.salePlanner;
  const slot = Number(target.dataset.trader);
  const existing = planner.offers.findIndex(offer => offer.name === target.value);
  if (existing === slot) return;
  if (existing >= 0) {
    [planner.offers[slot],planner.offers[existing]] = [planner.offers[existing],planner.offers[slot]];
  } else {
    const destination = planner.availableOffers.find(trader => trader.name === target.value);
    if (!destination) return;
    planner.offers[slot] = destination;
    if (!planner.quotes.has(destination.name)) planner.quotes.set(destination.name, {});
  }
  renderSaleOffers();
  focusSalePicker(`[data-trader="${slot}"]`);
}

function editSaleQuote(event) {
  const field = event.target.closest("[data-quote]");
  const planner = state.salePlanner, channel = saleMarket(planner.market);
  if (!field || planner.saving || !channel) return;
  field.dataset.quoteEdited = "true";
  const {name} = planner.offers[Number(field.dataset.quote)];
  const text = field.value.trim(), entered = Number(text.replace(",","."));
  const valid = /^\d+(?:[,.]\d*)?$/.test(text) && entered >= 30 && entered <= 130;
  const percentage = valid ? entered : null;
  field.setAttribute("aria-invalid", String(Boolean(text) && !valid));
  if (valid) planner.quotes.get(name)[field.dataset.item] = percentage;
  else delete planner.quotes.get(name)[field.dataset.item];
  updateSaleQuoteRecord(planner,channel,name,field.dataset.item,percentage,new Date().toISOString());
  const picked = planner.picks.get(field.dataset.item);
  if (saleRouteKey(picked) === saleRouteKey({trader:name,channel})) {
    if (valid) planner.picks.set(field.dataset.item,{...picked,percentage});
    else planner.picks.delete(field.dataset.item);
  }
  updateSaleDecisionTotals();
  refreshSaleChannelNote();
}

function saleQuoteFieldValue(item, slot) {
  const planner = state.salePlanner;
  const quote = planner.quotes.get(planner.offers[slot].name)?.[saleItemKey(item)];
  return Number.isFinite(quote) ? saleQuoteDisplay.format(quote) : "";
}

function formatSaleQuoteField(event) {
  const field = event.target.closest("[data-quote]");
  if (!field) return;
  const planner = state.salePlanner;
  const offer = planner.offers?.[Number(field.dataset.quote)];
  if (offer) field.value = saleQuoteFieldValue({itemId:field.dataset.item},Number(field.dataset.quote));
}

function chooseSaleTrader(event) {
  const planner = state.salePlanner;
  if (planner.saving) return;
  const button = event.target.closest("[data-pick], [data-route-pick]");
  if (!button || button.disabled) return;
  const item = sessionCatches(salePlannerSession()).find(item => saleItemKey(item) === button.dataset.item);
  let route;
  if (button.hasAttribute("data-route-pick")) route = saleCandidateRoutes(item)[Number(button.dataset.routePick)];
  else {
    const offer = planner.offers[Number(button.dataset.pick)], percentage = saleQuoteForSlot(item,Number(button.dataset.pick));
    if (percentage == null) return;
    route = {trader:offer.name,distance:offer.distance,percentage,channel:saleMarket(planner.market)};
  }
  if (!route) return;
  planner.picks.set(button.dataset.item,route);
  planner.planMode = "manual";
  const index = button.dataset.routePick;
  updateSaleDecisionTotals();
  if (index != null) $(`[data-route-pick="${index}"][data-item="${button.dataset.item}"]`,els.saleOffers)?.focus({preventScroll:true});
}

const saleGlyph = path => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor"
  stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path}</svg>`;
const saleIcons = {
  silver: '<img src="/silver.webp" alt="" aria-hidden="true">',
  offer: saleGlyph('<circle cx="15" cy="7" r="3.5"/><path d="M15 5.5v3M4 16h3l2-2h5a1.5 1.5 0 0 1 0 3h-2m3.5-.8 4-2a1 1 0 0 1 1.2 1.5l-4 3.5c-.5.4-1 .7-1.8.7H4z"/>'),
  distance: saleGlyph('<circle cx="4.8" cy="18.5" r="2.4"/><path d="M8.2 17.9c3.8-.5 4.8-2.5 5.5-5.2.5-1.8 1.2-3.4 2.8-4.7" stroke-dasharray="1.6 2.15"/><circle cx="19" cy="5.8" r="2.6"/>'),
  bargain: saleGlyph('<path d="M12 4v16m-4 0h8M5 7h14M5 7l-3 6h6L5 7m14 0-3 6h6l-3-6M2 13a3 3 0 0 0 6 0m8 0a3 3 0 0 0 6 0"/>'),
  calendar: saleGlyph('<rect x="4" y="5" width="16" height="15" rx="2"/><path d="M8 3v5m8-5v5M4 10h16"/>'),
  clock: saleGlyph('<circle cx="12" cy="12" r="9"/><path d="M12 7v5l4 2"/>'),
};

const saleDayFormat = new Intl.DateTimeFormat("en-GB", {day:"numeric",month:"short",year:"numeric",timeZone:"UTC"});
const saleMonthFormat = new Intl.DateTimeFormat("en-GB", {month:"long",year:"numeric",timeZone:"UTC"});
const salePad = value => String(value).padStart(2, "0");

function saleTimeText() {
  return salePad(state.salePlanner.hour) + ":" + salePad(state.salePlanner.minute);
}

function renderSaleClock() {
  els.saleClock.innerHTML = `<header class="panel-head"><h3>${saleIcons.calendar}Sold at</h3>
    <div class="date-tools"><span class="subtle" data-sale-date-label></span>
      <button type="button" data-sale-now>${saleIcons.clock}Now</button></div></header>
    <div class="date-duo">
      <div class="calendar fishing-date-calendar">
        <div class="month-bar fishing-date-month"><button type="button" data-sale-month="-1" aria-label="Previous month">‹</button>
          <strong data-sale-month-name></strong><button type="button" data-sale-month="1" aria-label="Next month">›</button></div>
        <div class="day-grid weekdays fishing-date-weekdays" aria-hidden="true">${["Mo","Tu","We","Th","Fr","Sa","Su"].map(day => `<span>${day}</span>`).join("")}</div>
        <div class="day-grid fishing-date-days" data-sale-days aria-label="Days of the month"></div>
      </div>
      <div class="clock fishing-clock" aria-label="Sale time">
        <div class="clock-modes fishing-clock-modes" role="group" aria-label="Time to edit">
          <button type="button" data-sale-mode="hours" data-unit="Hours"><strong data-sale-hour-text></strong></button>
          <button type="button" data-sale-mode="minutes" data-unit="Minutes"><strong data-sale-minute-text></strong></button>
        </div>
        <div class="dial fishing-clock-dial" data-sale-dial role="group" tabindex="0"><span class="clock-hand fishing-clock-hand" aria-hidden="true"></span>
          <span class="clock-pin fishing-clock-pin" aria-hidden="true"></span><div class="dial-digits" data-sale-digits></div></div>
        <div class="clock-extra fishing-clock-extra" data-sale-period-selector role="group" aria-label="Time of day">
          <button type="button" data-sale-period="0">AM</button><button type="button" data-sale-period="12">PM</button></div>
        <div class="clock-extra fishing-clock-extra" data-sale-precision hidden>
          <button type="button" data-sale-adjust="-1" aria-label="Subtract one minute">−</button>
          <input type="number" inputmode="numeric" min="0" max="59" step="1" data-sale-minute-input aria-label="Exact minutes">
          <button type="button" data-sale-adjust="1" aria-label="Add one minute">+</button>
        </div>
      </div>
    </div>`;
  $("[data-sale-dial] .clock-hand", els.saleClock).style.setProperty("--angle", state.salePlanner.handDegrees + "deg");
  updateSaleCalendar();
  updateSaleClock();
}

function updateSaleCalendar() {
  const planner = state.salePlanner;
  const [year, month] = planner.month.split("-").map(Number);
  const start = new Date(Date.UTC(year,month-1,1));
  $("[data-sale-month-name]", els.saleClock).textContent = saleMonthFormat.format(start);
  $("[data-sale-days]", els.saleClock).innerHTML = fishingDateTimeUi.days(planner.month).map(({key,day,outside})=>
    `<button type="button" data-sale-day="${key}" class="${outside ? "outside" : ""}"
      aria-label="${saleDayFormat.format(new Date(key+"T12:00Z"))}" aria-pressed="false">${day}</button>`).join("");
  updateSaleDateLabel();
}

function updateSaleDateLabel() {
  const date = state.salePlanner.date;
  $("[data-sale-date-label]", els.saleClock).textContent = saleDayFormat.format(new Date(date + "T12:00Z"));
  for (const button of els.saleClock.querySelectorAll("[data-sale-day]")) {
    button.setAttribute("aria-pressed", String(button.dataset.saleDay === date));
  }
}

function updateSaleClock() {
  const planner = state.salePlanner;
  const minutes = planner.mode === "minutes";
  $("[data-sale-hour-text]", els.saleClock).textContent = salePad(planner.hour);
  $("[data-sale-minute-text]", els.saleClock).textContent = salePad(planner.minute);
  $("[data-sale-minute-input]", els.saleClock).value = salePad(planner.minute);
  $("[data-sale-period-selector]", els.saleClock).hidden = minutes;
  $("[data-sale-precision]", els.saleClock).hidden = !minutes;
  for (const button of els.saleClock.querySelectorAll("[data-sale-mode], [data-sale-period]")) {
    const active = button.dataset.saleMode
      ? button.dataset.saleMode === planner.mode
      : Number(button.dataset.salePeriod) === Math.floor(planner.hour / 12) * 12;
    button.setAttribute("aria-pressed", String(active));
  }
  const dial = $("[data-sale-dial]", els.saleClock);
  const digits = $("[data-sale-digits]", els.saleClock);
  dial.setAttribute("aria-label", minutes ? "Choose a minute" : "Choose an hour");
  if (digits.dataset.unit !== planner.mode) {
    digits.dataset.unit = planner.mode;
    digits.innerHTML = fishingDateTimeUi.ticks(minutes ? "minute" : "hour").map(({value,label,x,y})=>
      `<button type="button" class="clock-number fishing-clock-number" style="left:${x}%;top:${y}%" data-sale-tick="${value}"
        aria-label="${minutes ? "Set minutes to " : "Set hour to "}${label}">${label}</button>`).join("");
  }
  const choice = minutes ? planner.minute : planner.hour % 12;
  for (const button of digits.querySelectorAll("[data-sale-tick]")) {
    button.setAttribute("aria-pressed", String(Number(button.dataset.saleTick) === choice));
  }
  planner.handDegrees = fishingDateTimeUi.angle(planner.handDegrees,choice,minutes ? "minute" : "hour");
  $(".clock-hand", dial).style.setProperty("--angle", planner.handDegrees + "deg");
}

function selectSaleTimeMode(mode) {
  const planner = state.salePlanner;
  cancelSaleDial?.();
  const changed = planner.mode !== mode;
  planner.mode = mode;
  updateSaleClock();
  if (changed) fishingDateTimeUi.animate($("[data-sale-digits]",els.saleClock));
}

function bindSaleClockPointer() {
  cancelSaleDial = bindFishingDial(els.saleClock, {
    stage: () => !state.salePlanner.saving && (state.salePlanner.mode === "hours" ? "hour" : "minute"),
    value: stage => stage === "hour" ? state.salePlanner.hour % 12 : state.salePlanner.minute,
    select(stage, value) {
      const planner = state.salePlanner;
      if (stage === "hour") planner.hour = Math.floor(planner.hour/12)*12 + value;
      else planner.minute = value;
      updateSaleClock();
    },
    advance: () => selectSaleTimeMode("minutes"),
  });
  els.saleClock.addEventListener("keydown",event=>{
    if (!event.target.matches('[data-sale-dial]') || state.salePlanner.saving) return;
    const planner=state.salePlanner,shift={ArrowUp:1,ArrowRight:1,ArrowDown:-1,ArrowLeft:-1}[event.key];
    if (shift) {
      event.preventDefault();
      if (planner.mode === "hours") planner.hour=(planner.hour+shift+24)%24;
      else planner.minute=(planner.minute+shift+60)%60;
      updateSaleClock();
    } else if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();selectSaleTimeMode("minutes");$('[data-sale-minute-input]',els.saleClock).focus();
    }
  });
}

function onSaleClockChange(event) {
  const planner = state.salePlanner;
  if (!event.target.matches("[data-sale-minute-input]") || planner.saving) return;
  if (event.target.value !== "") planner.minute = Math.max(0,Math.min(59,Math.trunc(Number(event.target.value))));
  updateSaleClock();
}

function onSaleClockClick(event) {
  const button = event.target.closest("button");
  const planner = state.salePlanner;
  if (!button || planner.saving) return;
  const key = button.dataset;
  if (key.saleMonth) {
    const [year, month] = planner.month.split("-").map(Number);
    planner.month = new Date(Date.UTC(year,month-1+Number(key.saleMonth),1)).toISOString().slice(0,7);
    updateSaleCalendar();
  } else if (key.saleDay) {
    planner.date = key.saleDay;
    updateSaleDateLabel();
  } else if (key.saleNow !== undefined) {
    const now = new Date();
    planner.date = localDateTimeInput(now).slice(0,10);
    planner.month = planner.date.slice(0,7);
    planner.hour = now.getHours();
    planner.minute = now.getMinutes();
    updateSaleCalendar();
    updateSaleClock();
  } else if (key.saleMode) {
    selectSaleTimeMode(key.saleMode);
  } else if (key.salePeriod !== undefined) {
    planner.hour = planner.hour % 12 + Number(key.salePeriod);
    updateSaleClock();
  } else if (key.saleAdjust) {
    planner.minute = (planner.minute + Number(key.saleAdjust) + 60) % 60;
    updateSaleClock();
  } else if (key.saleTick !== undefined) {
    if (planner.mode === "hours") {
      planner.hour = Math.floor(planner.hour/12)*12 + Number(key.saleTick);
      selectSaleTimeMode("minutes");
      $('[data-sale-mode="minutes"]', els.saleClock).focus();
    } else {
      planner.minute = Number(key.saleTick);
      updateSaleClock();
    }
  }
}

function saleRouteSummary(route) {
  if (!route?.trader) return '<span class="sale-route-empty">Choose an offer</span>';
  const channel = route.channel;
  return `<div class="sale-route-caption"><span>${locationSuggestionIcon()} Sell at</span>
    ${route.percentage != null ? `<span>${number(route.percentage,1)}%</span>` : ""}</div>
    <div class="sale-route-destination"><strong>${escapeHtml(route.trader)}</strong>
    ${channel ? `<span>${escapeHtml(`${channel.group} ${channel.channel}`)}</span>` : ""}</div>`;
}

function renderSaleRouteChoices(items, plans) {
  const planner = state.salePlanner;
  const priced = plans.profit.picks.size;
  const coverage = priced < items.length ? `${priced} of ${items.length} fish types priced` : "";
  const gain = plans.profit.total - plans.convenient.total;
  for (const button of $$("[data-sale-plan]",els.saleTraders)) {
    const mode = button.dataset.salePlan, {total} = plans[mode];
    button.setAttribute("aria-pressed", String(mode === planner.planMode));
    $(".sale-plan-value strong",button).textContent = priced ? saleCompact.format(total) : "—";
    const estimate = priced ? `${number(total)} silver before freshness` : "Payout unavailable";
    const rule = mode === "convenient" ? "Groups nearby sales within 15% of each fish’s best payout." : "Takes the highest known payout for each fish.";
    const difference = mode === "profit" && priced
      ? (gain ? `+${saleCompact.format(gain)} over Convenient` : "Same payout as Convenient") : "";
    button.ariaDescription = rule;
    button.setAttribute("aria-label", [button.firstElementChild.textContent, estimate, coverage, difference].filter(Boolean).join(", "));
  }
  const all = $("[data-sale-all-offers]",els.saleTraders);
  all?.setAttribute("aria-expanded",String(planner.showAllOffers));
  if (all) all.textContent = planner.showAllOffers ? "Hide offers" : "All offers";
  const summaries = $$("[data-route-summary]",els.saleOffers);
  const optionLists = $$("[data-route-options]",els.saleOffers);
  for (const [index,item] of items.entries()) {
    const key = saleItemKey(item), picked = planner.picks.get(key);
    const summary = summaries[index], options = optionLists[index];
    const markup = saleRouteSummary(picked);
    if (summary && summary._routeMarkup !== markup) {
      summary.innerHTML = markup;
      summary._routeMarkup = markup;
    }
    if (!options) continue;
    options.hidden = !planner.showAllOffers;
    if (!planner.showAllOffers) continue;
    const routes = saleCandidateRoutes(item);
    options.innerHTML = routes.length ? routes.map((route,index) => {
      const amount = saleRouteAmount(item,route), selected = saleRouteKey(route) === saleRouteKey(picked);
      return `<button type="button" class="sale-route-choice" data-item="${escapeHtml(key)}" data-route-pick="${index}" aria-pressed="${selected}" aria-description="${escapeHtml(route.observedAt ? "Checked " + formatDate(route.observedAt) : "Saved sale")}">
        <span><b>${escapeHtml(route.trader)}</b><small>${escapeHtml(route.channel ? `${route.channel.region} · ${route.channel.group} ${route.channel.channel}` : "Saved sale")}</small></span>
        <span>${number(route.percentage,1)}%</span><strong>${amount == null ? "—" : saleCompact.format(amount)}</strong></button>`;
    }).join("") : '<p class="sale-no-offers">No prices entered yet</p>';
  }
}

function updateSaleDecisionTotals() {
  const session = salePlannerSession();
  if (!session) return;
  const items = sessionCatches(session).filter(item => item.count > 0);
  const itemsById = new Map(items.map(item => [saleItemKey(item),item]));
  const plans = applySalePlan(items);
  const amounts = saleAmounts(session, items);
  renderSaleRouteChoices(items, plans);
  for (const button of els.saleOffers.querySelectorAll("[data-pick]")) {
    const slot = Number(button.dataset.pick);
    const item = itemsById.get(button.dataset.item);
    const offer = state.salePlanner.offers[slot];
    const picked = state.salePlanner.picks.get(button.dataset.item);
    const selected = saleRouteKey(picked) === saleRouteKey({trader:offer.name,channel:saleMarket(state.salePlanner.market)});
    const base = saleItemBaseValue(item);
    const total = base == null || offer.distance == null || saleQuoteForSlot(item,slot) == null ? null
      : saleCompact.format(saleProjection(base,saleQuoteForSlot(item,slot),offer.distance,amounts.bargainRate));
    button.textContent = total ?? "—";
    button.disabled = saleQuoteForSlot(item,slot) == null || state.salePlanner.saving;
    button.setAttribute("aria-label", `Sell ${item.name} at ${offer.name}, ${total == null ? "estimate unavailable" : `estimated ${total} silver`}`);
    button.setAttribute("aria-pressed", String(selected));
    button.closest(".offer").classList.toggle("picked", selected);
  }
  const rows = [
    ["Base fish value", "silver", amounts.base, ""],
    ["Trader’s offer", "offer", amounts.offer, ""],
    ["Distance bonus", "distance", amounts.distance, "+"],
    ["Bargain bonus", "bargain", amounts.bargain, "+"],
  ];
  els.saleChosenSummary.innerHTML = `<header class="panel-head"><h3>Sale breakdown</h3></header><dl class="numbers">
    ${rows.map(([label,icon,value,sign]) => `<div class="number-row"><dt><span class="glyph">${saleIcons[icon]}</span>${label}</dt>
      <dd>${value == null ? "—" : (value > 0 ? sign : "") + number(value)}
      ${icon === "bargain" ? `<small>+${number(amounts.bargainRate,1)}%</small>` : ""}</dd></div>`).join("")}</dl>
    <div class="estimate"><div><b>Estimated sale</b>${amounts.missing ? `<small>${amounts.missing}</small>` : "<small>Before freshness</small>"}</div>
      <strong aria-live="polite" aria-label="${amounts.missing ?? number(amounts.total) + " silver"}">${amounts.total == null ? "—" : number(amounts.total)}</strong></div>`;
  els.saleEstimate.disabled = state.salePlanner.market?.loading || amounts.total == null || amounts.total <= 0;
}

async function saveRecordedSale(kind) {
  const session = salePlannerSession();
  const planner = state.salePlanner;
  if (!session || planner.saving || planner.market?.loading) return;
  const items = sessionCatches(session);
  const values = saleAmounts(session, items);
  const finalAmount = kind === "estimated" ? values.total : wholeAmount(els.saleFinalAmount.value);
  const time = planner.date + "T" + saleTimeText();
  const soldAt = new Date(time === planner.originalTime ? planner.originalSoldAt : time);
  if (!Number.isFinite(soldAt.getTime()) || localDateTimeInput(soldAt) !== time) {
    showToast("Choose a valid local sale time.", true);
    return;
  }
  if (!Number.isFinite(finalAmount) || finalAmount <= 0 || finalAmount > 100000000000000) {
    showToast(kind === "actual" ? "Enter the silver received in game." : "A complete estimate is required.", true);
    if (kind === "actual") els.saleFinalAmount.focus();
    return;
  }
  const used = [...new Set([...planner.picks.values()].map(route => route.trader))];
  const destination = used.length === 1 ? used[0] : used.length ? "Multiple traders" : "Unspecified";
  const detailTraders = planner.offers.map(offer => ({
    name:offer.name,
    distance:offer.distance ?? 0,
    quotes:Object.fromEntries(items.flatMap(item => {
      const quote = saleQuoteFor({quotes:planner.quotes.get(offer.name)},item);
      return quote == null ? [] : [[saleItemKey(item),quote]];
    })),
  }));
  planner.saving = true;
  els.saleSave.disabled = els.saleEstimate.disabled = els.saleDelete.disabled = true;
  try {
    await saleQuoteWrites.catch(() => {});
    if (planner.quoteFailures?.size) throw new Error("Save the prices again first.");
    await request(`/api/sessions/${encodeURIComponent(session.id)}/sale`, {
      method: "PUT",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        soldAt: soldAt.toISOString(),
        destination,
        currentTankValue: Math.max(0, Math.round(sessionValue(session))),
        marketPercent: values.offer != null && values.base > 0 ? Math.max(30,Math.min(130,values.offer / values.base * 100)) : 100,
        distanceBonusPercent: used.length === 1 ? [...planner.picks.values()][0].distance ?? 0 : 0,
        bargainBonusPercent: values.bargainRate,
        finalAmount: Math.round(finalAmount),
        details: {kind,traders:detailTraders,picks:Object.fromEntries(items.map(item => [saleItemKey(item),planner.offers.findIndex(offer => offer.name === planner.picks.get(saleItemKey(item))?.trader)])),
          routes:Object.fromEntries([...planner.picks].map(([key,route]) => [key,{trader:route.trader,distance:route.distance,
            ...(route.percentage != null ? {percentage:route.percentage} : {}),...(route.channel ? {channel:route.channel} : {})}])) ,
          ...(saleMarket(planner.market) ? {channel:saleMarket(planner.market)} : {})},
      }),
    });
    await loadSessions();
    planner.saving = false;
    closeSalePlanner();
    if ($("#page-journal").classList.contains("is-active")) revealSavedHaul(state.sessions.find(row => String(row.id) === String(session.id)));
    renderJournal();
    refreshSalesCalendarAfterSale(session.id);
    showToast(kind === "actual" ? "Actual sale recorded." : "Estimated sale recorded.");
  } catch (error) {
    showToast(error.message, true);
  } finally {
    planner.saving = false;
    els.saleSave.disabled = els.saleDelete.disabled = false;
    els.saleEstimate.disabled = values.total == null || values.total <= 0;
  }
}

async function deleteRecordedSale() {
  const id = state.salePlanner.sessionId;
  if (!id || !window.confirm("Remove this recorded sale? The fishing haul will stay in your journal.")) return;
  try {
    await request(`/api/sessions/${encodeURIComponent(id)}/sale`, { method: "DELETE" });
    await loadSessions();
    closeSalePlanner();
    renderJournal();
    refreshSalesCalendarAfterSale(id);
    showToast("Recorded sale removed.");
  } catch (error) { showToast(error.message, true); }
}

function formatDate(value) {
  const date = new Date(value || Date.now());
  return new Intl.DateTimeFormat("en-GB", { day: "2-digit", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }).format(date);
}

function journalDateMatches(value) {
  const timestamp = new Date(value).getTime();
  if (!Number.isFinite(timestamp)) return false;
  const from = state.journalFilters.from ? new Date(`${state.journalFilters.from}T00:00:00`).getTime() : null;
  const to = state.journalFilters.to ? new Date(`${state.journalFilters.to}T23:59:59.999`).getTime() : null;
  return (from == null || timestamp >= from) && (to == null || timestamp <= to);
}

function journalSaleStatus(session) {
  const sale = sessionSale(session);
  if (isLegacyAggregateSession(session)) return null;
  if (!sale) return "unsold";
  if (sale.details?.kind === "estimated") return "estimated";
  const amount = finiteNumberOrNull(sale.finalAmount);
  return sale.soldAt && Number.isFinite(+new Date(sale.soldAt)) && amount != null && amount >= 0 ? "sold" : null;
}

function matchesJournalFilters(session) {
  const {mode, status} = state.journalFilters;
  if (mode === "sales") {
    return journalSaleStatus(session) === "sold" && journalDateMatches(sessionSale(session).soldAt);
  }
  if (status !== "all" && status !== journalSaleStatus(session)) return false;
  return journalDateMatches(session.caughtAt || session.caught_at || session.createdAt || session.created_at);
}

function filteredJournalSessions() {
  return state.sessions.filter(matchesJournalFilters);
}

function journalSilver(value, description = `${number(value)} silver`, tag = "strong") {
  return `<${tag} class="journal-silver" aria-label="${escapeHtml(description)}"><img src="/silver.webp" alt="" aria-hidden="true">${silver(value)}</${tag}>`;
}

const calendarMonthLabel = new Intl.DateTimeFormat("en-GB", {month:"long",year:"numeric"});
const calendarDayLabel = new Intl.DateTimeFormat("en-GB", {weekday:"long",day:"numeric",month:"long",year:"numeric"});
const calendarWeekdayLabel = new Intl.DateTimeFormat("en-GB", {weekday:"long"});
const calendarDetailMonth = new Intl.DateTimeFormat("en-GB", {month:"long"});
const calendarShortMonth = new Intl.DateTimeFormat("en-GB", {month:"short"});

function calendarDate(date, days = 0) {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate() + days, 12);
}

function calendarWeekRange(date) {
  const start = calendarDate(date, -((date.getDay() + 6) % 7));
  return {start, end: calendarDate(start, 6)};
}

function calendarWeekTitle(start, end) {
  if (start.getFullYear() !== end.getFullYear()) {
    const label = new Intl.DateTimeFormat("en-GB", {day:"numeric",month:"long",year:"numeric"});
    return `${label.format(start)} – ${label.format(end)}`;
  }
  if (start.getMonth() !== end.getMonth()) {
    return `${start.getDate()} ${calendarDetailMonth.format(start)} – ${end.getDate()} ${calendarDetailMonth.format(end)}`;
  }
  return `${start.getDate()}–${end.getDate()} ${calendarDetailMonth.format(end)}`;
}

function calendarSaleEntries() {
  return state.sessions.flatMap(session => {
    const sale = sessionSale(session);
    if (journalSaleStatus(session) !== "sold") return [];
    const date = new Date(sale.soldAt);
    const amount = finiteNumberOrNull(sale.finalAmount);
    return [{session, sale, date, key:localDateTimeParts(date).date, amount}];
  }).sort((a,b) => b.date - a.date);
}

function calendarSaleTotal(entries) {
  return entries.reduce((total, entry) => total + entry.amount, 0);
}

function calendarAmount(amount) {
  return `<strong class="calendar-amount"><img src="/silver.webp" alt=""><span>${number(amount)}</span><span class="calendar-visually-hidden"> silver</span></strong>`;
}

function renderSalesCalendar() {
  const today = calendarDate(new Date());
  const todayKey = localDateTimeParts(today).date;
  const entries = calendarSaleEntries();
  const selected = state.calendarDay ??= today;
  const selectedKey = localDateTimeParts(selected).date;
  const weekly = state.calendarView === "week";
  const root = els["page-calendar"].querySelector(".calendar-content");
  root.dataset.calendarPeriod = weekly ? "week" : "month";
  for (const button of $$("[data-calendar-view]", root)) {
    button.setAttribute("aria-pressed", button.dataset.calendarView === state.calendarView);
  }
  $(".calendar-month-nav", root).setAttribute("aria-label", weekly ? "Change week" : "Change month");
  for (const button of $$("[data-calendar-step]", root)) {
    button.setAttribute("aria-label", `${Number(button.dataset.calendarStep) < 0 ? "Previous" : "Next"} ${weekly ? "week" : "month"}`);
  }
  els.calendarDays.setAttribute("aria-label", weekly ? "Days of the week" : "Days of the month");
  $(".calendar-weekdays", root).hidden = weekly;
  const selectors = $(".calendar-week-selectors", root);
  selectors.hidden = weekly;
  const first = new Date(selected.getFullYear(), selected.getMonth(), 1, 12);
  const last = new Date(selected.getFullYear(), selected.getMonth() + 1, 0, 12);
  const offset = (first.getDay() + 6) % 7;
  const byDay = new Map();
  for (const entry of entries) {
    if (!byDay.has(entry.key)) byDay.set(entry.key, []);
    byDay.get(entry.key).push(entry);
  }
  const range = calendarWeekRange(selected);
  const weekStart = localDateTimeParts(range.start).date;
  const weekEnd = localDateTimeParts(range.end).date;
  const period = entries.filter(entry => weekly
    ? entry.key >= weekStart && entry.key <= weekEnd
    : entry.key.startsWith(selectedKey.slice(0,7)));
  const dayButtonHadFocus = els.calendarDays.contains(document.activeElement);
  const monthTitle = weekly ? calendarWeekTitle(range.start, range.end) : calendarMonthLabel.format(first);
  if (els.calendarMonthTitle.textContent !== monthTitle) els.calendarMonthTitle.textContent = monthTitle;
  els.calendarTotals.innerHTML = `
    <div class="calendar-month-count"><span>Sales this ${weekly ? "week" : "month"}</span><strong>${number(period.length)}</strong></div>
    ${calendarAmount(calendarSaleTotal(period))}`;
  els.calendarTotals.setAttribute("aria-label", `${weekly ? "Weekly" : "Monthly"} sales totals`);
  const dayCount = weekly ? 7 : 7 * Math.ceil((offset + last.getDate()) / 7);
  selectors.innerHTML = weekly ? "" : Array.from({length:dayCount / 7}, (_,index) => {
    const start = calendarDate(first,index * 7 - offset);
    const end = calendarDate(start,6);
    const key = localDateTimeParts(start).date;
    const label = `View week ${calendarDayLabel.format(start)} to ${calendarDayLabel.format(end)}`;
    return `<button type="button" class="calendar-open-week${selectedKey >= key && selectedKey <= localDateTimeParts(end).date ? " has-selected-day" : ""}"
      data-calendar-open-week="${key}" aria-label="${escapeHtml(label)}"><span><svg viewBox="0 0 16 16" aria-hidden="true"><path d="m6 4 4 4-4 4" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/></svg></span></button>`;
  }).join("");
  selectors.style.gridTemplateRows = `repeat(${dayCount / 7},minmax(0,1fr))`;
  els.calendarDays.innerHTML = Array.from({length:dayCount}, (_,index) => {
    const date = weekly ? calendarDate(range.start,index) : calendarDate(first,index - offset);
    const key = localDateTimeParts(date).date;
    const outside = !weekly && date.getMonth() !== first.getMonth();
    const active = key === selectedKey;
    const isToday = key === todayKey;
    const sales = byDay.get(key) || [];
    const total = calendarSaleTotal(sales);
    const descriptions = [calendarDayLabel.format(date)];
    if (sales.length) descriptions.push(`${number(total)} silver`);
    if (outside) descriptions.push("Outside displayed month");
    else if (!sales.length) descriptions.push("No sales");
    return `<button type="button" class="calendar-day${outside ? " is-outside" : ""}${sales.length ? " has-sales" : ""}"
      data-calendar-day="${key}" tabindex="${active ? 0 : -1}" aria-pressed="${active}"${isToday ? ' aria-current="date"' : ""}
      aria-label="${descriptions.join(", ")}">
      ${weekly ? `<span class="calendar-week-cell-heading"><span>${calendarWeekdayLabel.format(date)}</span><strong>${date.getDate()}</strong></span>`
        : `<span class="calendar-day-top"><strong>${date.getDate()}</strong>${isToday ? "<small>Today</small>" : ""}</span>`}
      ${sales.length ? `<span class="calendar-day-received">${silver(total)}</span>` : ""}
    </button>`;
  }).join("");
  const sales = weekly ? period : byDay.get(selectedKey) || [];
  root.dataset.calendarDaySales = String(sales.length);
  els.calendarDayTitle.classList.toggle("is-week",weekly);
  els.calendarDayTitle.setAttribute("aria-label", weekly ? monthTitle : calendarDayLabel.format(selected));
  els.calendarDayTitle.innerHTML = `
    <span class="calendar-date-weekday">${weekly ? "Week" : calendarWeekdayLabel.format(selected)}</span>
    <span class="calendar-date-number">${weekly ? `${range.start.getDate()}–${range.end.getDate()}` : selected.getDate()}</span>
    <span class="calendar-date-month">${weekly ? range.start.getMonth() === range.end.getMonth() ? calendarDetailMonth.format(range.end) : `${calendarShortMonth.format(range.start)} · ${calendarShortMonth.format(range.end)}` : calendarDetailMonth.format(selected)}</span>`;
  const dayTotal = $(".calendar-day-total", root);
  dayTotal.hidden = !sales.length;
  dayTotal.innerHTML = sales.length ? calendarAmount(calendarSaleTotal(sales)) : "";
  els.calendarDaySales.innerHTML = sales.length
    ? weekly ? calendarWeekSummary(sales) : `<ol class="calendar-sale-list">${sales.map(calendarSaleRow).join("")}</ol>`
    : '<p class="calendar-empty">No sales recorded</p>';
  if (dayButtonHadFocus) focusSelectedCalendarDay();
  const board = $(".calendar-board",root);
  if (weekly) {
    const button = $('[data-calendar-day][aria-pressed="true"]',els.calendarDays);
    const bounds = board.getBoundingClientRect();
    const dayBounds = button.getBoundingClientRect();
    if (dayBounds.left < bounds.left) board.scrollLeft -= bounds.left - dayBounds.left;
    else if (dayBounds.right > bounds.right) board.scrollLeft += dayBounds.right - bounds.right;
  } else board.scrollLeft = 0;
  window.FishEnjoyers?.draw(entries);
}

function calendarFishSummary(items, percentages = new Map()) {
  return `<span class="calendar-fish-summary">${items.map(item => {
    const percentage = percentages.get(saleItemKey(item));
    return `<span class="calendar-fish">
      <img class="grade-frame ${itemGradeClass(item.grade)}" src="/icon/${item.itemId}.webp" alt="${escapeHtml(item.name)}">
      <span class="calendar-fish-value"><b>×${number(item.count)}</b>${percentage != null ? `<span class="calendar-fish-percent">${number(percentage,1)}%</span>` : ""}</span>
    </span>`;
  }).join("")}</span>`;
}

function calendarWeekSummary(sales) {
  const fish = new Map(), locations = new Set();
  for (const {session} of sales) {
    locations.add(session.locationName || session.zoneName || "Unknown catch location");
    for (const item of sessionCatches(session)) {
      if (item.count <= 0) continue;
      const key = saleItemKey(item);
      if (!fish.has(key)) fish.set(key,{...item,count:0});
      fish.get(key).count += item.count;
    }
  }
  return `<div class="calendar-week-summary"><span class="calendar-sale-origin">${locationSuggestionIcon()}${[...locations].map(escapeHtml).join(" · ")}</span>
    ${calendarFishSummary([...fish.values()].sort((a,b) => b.count-a.count || a.name.localeCompare(b.name)))}</div>`;
}

function calendarWeekSummary(sales) {
  const fish = new Map(), spots = new Set();
  for (const {session} of sales) {
    spots.add(session.locationName || session.zoneName || "Unknown catch location");
    for (const item of sessionCatches(session)) {
      if (item.count <= 0) continue;
      const key = saleItemKey(item), known = fish.get(key);
      if (known) known.count += item.count;
      else fish.set(key,{...item});
    }
  }
  return `<div class="calendar-week-summary"><div class="calendar-week-spots">${[...spots].map(name => `<span class="calendar-sale-origin">${locationSuggestionIcon()}${escapeHtml(name)}</span>`).join("")}</div>
    <div class="calendar-fish-summary">${[...fish.values()].sort((a,b) => b.count-a.count || a.name.localeCompare(b.name)).map(item => `<span class="calendar-fish" data-week-fish="${escapeHtml(saleItemKey(item))}">
      <img class="grade-frame ${itemGradeClass(item.grade)}" src="/icon/${item.itemId}.webp" alt="${escapeHtml(item.name)}"><span class="calendar-fish-value"><b>×${number(item.count)}</b></span></span>`).join("")}</div></div>`;
}

function calendarSaleRow({session, sale, amount}) {
  const location = session.locationName || session.location_name || session.zoneName || session.zone_name || "Unknown catch location";
  const items = sessionCatches(session).filter(item => item.count > 0).sort((a,b) => b.count - a.count);
  const percentages = new Map(items.flatMap(item => {
    const key = saleItemKey(item), route = sale.details?.routes?.[key];
    const trader = sale.details?.traders?.[sale.details?.picks?.[key]];
    const percentage = route ? route.percentage : trader?.quotes?.[key];
    const entered = percentage >= 30 && percentage <= 130 && (route || percentage !== 100);
    return entered ? [[key,percentage]] : [];
  }));
  return `<li><button type="button" class="calendar-sale" data-calendar-sale="${escapeHtml(session.id)}">
    <span class="calendar-sale-main"><span class="calendar-sale-origin">${locationSuggestionIcon()}${escapeHtml(location)}</span><span class="calendar-sale-value">${calendarAmount(amount)}</span></span>
    ${calendarFishSummary(items,percentages)}
    <svg class="calendar-sale-chevron" viewBox="0 0 16 16" aria-hidden="true"><path d="m6 4 4 4-4 4" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/></svg>
    <span class="calendar-visually-hidden">Open sale details</span></button></li>`;
}

function focusSelectedCalendarDay() {
  $('[data-calendar-day][aria-pressed="true"]',els.calendarDays)?.focus({preventScroll:true});
}

function refreshSalesCalendarAfterSale(id) {
  if (!els["page-calendar"]?.classList.contains("is-active")) return;
  renderSalesCalendar();
  const saleButton = $$("[data-calendar-sale]",els.calendarDaySales).find(button => button.dataset.calendarSale === String(id));
  if (saleButton) saleButton.focus();
  else focusSelectedCalendarDay();
}

function bindSalesCalendar() {
  const view = els["page-calendar"];
  view.addEventListener("click", event => {
    const sale = event.target.closest("[data-calendar-sale]");
    if (sale) return openSalePlanner(sale.dataset.calendarSale);
    const day = event.target.closest("[data-calendar-day]");
    const step = event.target.closest("[data-calendar-step]");
    const mode = event.target.closest("[data-calendar-view]");
    const week = event.target.closest("[data-calendar-open-week]");
    if (day) state.calendarDay = new Date(day.dataset.calendarDay + "T12:00:00");
    else if (mode) state.calendarView = mode.dataset.calendarView;
    else if (week) {
      const weekday = (state.calendarDay.getDay() + 6) % 7;
      state.calendarDay = calendarDate(new Date(week.dataset.calendarOpenWeek + "T12:00:00"),weekday);
      state.calendarView = "week";
    }
    else if (step) {
      const selected = state.calendarDay;
      state.calendarDay = state.calendarView === "week"
        ? calendarDate(selected,Number(step.dataset.calendarStep) * 7)
        : new Date(selected.getFullYear(), selected.getMonth() + Number(step.dataset.calendarStep), 1, 12);
    } else if (event.target.closest("[data-calendar-today]")) state.calendarDay = calendarDate(new Date());
    else return;
    renderSalesCalendar();
    if (day) focusSelectedCalendarDay();
    if (week) $('[data-calendar-view="week"]',view).focus({preventScroll:true});
  });
  $(".calendar-view-switch",view).addEventListener("keydown", event => {
    if (!event.target.matches("[data-calendar-view]") || !["ArrowLeft","ArrowRight"].includes(event.key)) return;
    event.preventDefault();
    state.calendarView = state.calendarView === "week" ? "month" : "week";
    renderSalesCalendar();
    $(`[data-calendar-view="${state.calendarView}"]`,view).focus({preventScroll:true});
  });
  els.calendarDays.addEventListener("keydown", event => {
    if (!event.target.matches("[data-calendar-day]")) return;
    const offsets = {ArrowLeft:-1,ArrowRight:1,ArrowUp:-7,ArrowDown:7};
    if (!Object.hasOwn(offsets,event.key)) return;
    event.preventDefault();
    state.calendarDay = calendarDate(state.calendarDay,offsets[event.key]);
    renderSalesCalendar();
  });
}

function renderJournal() {
  journalObserver?.disconnect();
  journalObserver = null;
  const sessions = filteredJournalSessions();
  const totalFish = sessions.reduce((sum,session) => sum + sessionTotal(session),0);
  const legacyAggregateCount = sessions.filter(isLegacyAggregateSession).length;
  const valueSessions = sessions.filter(session => !isLegacyAggregateSession(session));
  const totalValue = valueSessions.reduce((sum,session) => sum + sessionValue(session),0);
  const unknownFish = valueSessions.reduce((sum,session) => sum + fishValueSummary(sessionCatches(session)).unknownFish,0);
  const totalValueKnown = !unknownFish && (sessions.length === 0 || valueSessions.length > 0);
  const legacyValueSummary = legacyAggregateCount
    ? `<small class="journal-legacy-value-summary">Excludes ${number(legacyAggregateCount)} aggregate-only ${legacyAggregateCount === 1 ? "import" : "imports"}</small>`
    : "";
  const allSales = sessions.map(sessionSale).filter(Boolean);
  const sales = sessions.filter(row => journalSaleStatus(row) === "sold").map(sessionSale);
  const estimates = allSales.filter(sale => sale.details?.kind === "estimated");
  const recordedValue = sales.reduce((sum, sale) => sum + Number(sale.finalAmount || 0), 0);
  const estimateSummary = estimates.length
    ? `<small>Estimated sales: ${journalSilver(estimates.reduce((sum,sale) => sum + sale.finalAmount,0), undefined, "span")}</small>`
    : "";
  const legacyReceivedEntries = sessions.map(legacyReceivedSilver).filter(value => value != null);
  const legacyReceivedValue = legacyReceivedEntries.reduce((sum, value) => sum + value, 0);
  const legacyReceivedSummary = legacyReceivedEntries.length
    ? `<small class="journal-legacy-summary">Legacy received: ${journalSilver(legacyReceivedValue, `${number(legacyReceivedValue)} silver received in v0.1.7`, "span")} &middot; ${number(legacyReceivedEntries.length)} imported ${legacyReceivedEntries.length === 1 ? "haul" : "hauls"}</small>`
    : "";
  els.journalStatusField.classList.toggle("is-hidden", state.journalFilters.mode === "sales");
  els.journalSummary.innerHTML = `<div class="summary-card"><span>${state.journalFilters.mode === "sales" ? "Sold hauls" : "Catches"}</span><strong>${number(sessions.length)}</strong></div><div class="summary-card"><span>Retained fish</span><strong>${number(totalFish)}</strong></div><div class="summary-card value-summary"><span>Base fish value</span>${totalValueKnown ? journalSilver(totalValue) : `<strong aria-label="${unknownFish ? `${number(unknownFish)} fish without prices` : "Not recorded for aggregate-only imports"}">—</strong>`}${unknownFish ? `<small>${number(unknownFish)} fish without prices</small>` : ""}${legacyValueSummary}</div><div class="summary-card value-summary recorded-summary"><span>Recorded sales</span>${sales.length ? journalSilver(recordedValue) : '<strong aria-label="No recorded actual sales">—</strong>'}<small>${number(sales.length)} actual ${sales.length === 1 ? "sale" : "sales"}</small>${estimateSummary}${legacyReceivedSummary}</div>`;
  if (!sessions.length) {
    const hasFilters = Boolean(state.journalFilters.from || state.journalFilters.to || state.journalFilters.status !== "all" || state.journalFilters.mode === "sales");
    els.journalList.innerHTML = `<div class="surface empty-state"><div class="empty-stack"><span></span><span></span><span></span></div><strong>${hasFilters ? "No matching journal entries" : "No saved hauls yet"}</strong>${hasFilters ? "" : `<button class="primary-button small" data-empty-add style="margin-top:16px">Add your first haul</button>`}</div>`;
    const add = $("[data-empty-add]", els.journalList);
    if (add) add.addEventListener("click", beginNewHaul);
    return;
  }
  const sorted = [...sessions].sort((a,b) => {
    const aDate = state.journalFilters.mode === "sales" ? sessionSale(a)?.soldAt : a.caughtAt || a.caught_at || a.createdAt || a.created_at;
    const bDate = state.journalFilters.mode === "sales" ? sessionSale(b)?.soldAt : b.caughtAt || b.caught_at || b.createdAt || b.created_at;
    return new Date(bDate) - new Date(aDate);
  });
  // Totals use every match. Attach rows just ahead of scrolling, including
  // a newly saved entry even when it belongs deep in the history.
  els.journalList.replaceChildren();
  const batchSize = 12;
  const reveal = journalRevealId == null ? -1 : sorted.findIndex(row => String(row.id) === journalRevealId);
  let end = 0;
  function paint(count) {
    const start = end;
    end = Math.min(start + count, sorted.length);
    const template = document.createElement("template");
    template.innerHTML = sorted.slice(start, end).map(journalRowHtml).join("");
    $$(".journal-row", template.content).forEach(bindJournalRow);
    els.journalList.append(template.content);
    if (end === sorted.length) return;
    const observer = new IntersectionObserver(entries => {
      if (journalObserver !== observer || !entries.some(entry => entry.isIntersecting)) return;
      observer.disconnect();
      journalObserver = null;
      paint(batchSize);
    }, { rootMargin: "800px" });
    journalObserver = observer;
    observer.observe(els.journalList.lastElementChild);
  }
  paint(typeof IntersectionObserver === "function" ? Math.max(reveal + 1, batchSize) : sorted.length);
}

function journalRowHtml(session) {
  const catches = sessionCatches(session).sort((a,b) => b.count - a.count);
  const legacyAggregate = isLegacyAggregateSession(session);
  const total = sessionTotal(session);
  const duration = Number((session.durationMinutes ?? session.duration_minutes) || 0);
  const zoneName = String(session.zoneName || session.zone_name || "Fishing table");
  const locationName = String(session.locationName || session.location_name || zoneName);
  const tool = setupToolMeta(session.equipment, session.method);
  const equipmentName = session.equipment || (session.method === "harpoon" ? "Harpoon" : "Fishing rod");
  const rawValue = fishValueSummary(catches);
  const sale = legacyAggregate ? null : sessionSale(session);
  const sold = state.journalFilters.mode === "sales" && sale?.soldAt;
  const receivedSilver = legacyReceivedSilver(session);
  const rawNotes = String(session.notes ?? "");
  const notes = rawNotes.trim() ? rawNotes : "";
  const profileName = String(session.profileName || session.profile_name || session.setupName || session.setup_name || "").trim();
  const setup = [
    legacyAggregate && profileName ? profileName : null,
    session.mastery != null && session.mastery !== "" && Number.isFinite(Number(session.mastery)) ? `${number(session.mastery)} mastery` : null,
    duration ? formatDuration(duration) : null,
    legacyAggregate ? "Imported v0.1.7 · read-only" : null,
  ].filter(Boolean);
  const fishDetails = legacyAggregate
    ? `<span class="journal-legacy-explainer"><strong>Aggregate retained count</strong><small>Fish species were not stored in v0.1.7.</small></span>`
    : catches.map(item => `<span class="fish-peek-item grade-frame ${itemGradeClass(item.grade)}" aria-description="${escapeHtml(item.name)} &middot; ${number(item.count)}"><img src="/icon/${item.itemId}.webp" alt=""><b>${number(item.count)}</b></span>`).join("");
  const values = legacyAggregate
    ? `<div class="journal-value is-tank is-empty"><span>Base fish value</span><strong aria-label="Not recorded">&mdash;</strong><small class="journal-value-note">Species were not stored</small></div><div class="journal-value is-sale${receivedSilver == null ? " is-empty" : ""}"><span>Legacy received</span>${receivedSilver == null ? `<strong aria-label="Not recorded">&mdash;</strong>` : journalSilver(receivedSilver)}</div>`
    : `<div class="journal-value is-tank"><span>Base fish value</span>${rawValue.total == null ? `<strong aria-label="${escapeHtml(fishValueDescription(rawValue))}">${silverOrUnknown(rawValue.total)}</strong>` : journalSilver(rawValue.total, fishValueDescription(rawValue))}${rawValue.total == null ? `<small class="journal-value-note">${fishValueDescription(rawValue)}</small>` : ""}</div><div class="journal-value is-sale${sale ? "" : " is-empty"}"><span>${sale?.details?.kind === "estimated" ? "Estimated sale" : "Recorded sale"}</span>${sale ? journalSilver(sale.finalAmount) : `<strong aria-label="No recorded sale">&mdash;</strong>`}</div>`;
  const actions = legacyAggregate
    ? `<span class="journal-legacy-lock" aria-description="This v0.1.7 entry contains aggregate totals, not editable fish species or a recalculable sale."><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 10V8a5 5 0 0 1 10 0v2h2v12H5V10h2Zm2 0h6V8a3 3 0 0 0-6 0v2Zm3 4a2 2 0 0 0-1 3.73V20h2v-2.27A2 2 0 0 0 12 14Z"/></svg><span>Read-only import</span></span>`
    : `<button type="button" class="journal-sale-button"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 5h16v3H4V5Zm1 5h14l-1 9H6l-1-9Zm5 2v5h4v-5h-4Z"/></svg><span>${sale ? "Sale details" : "Where to sell?"}</span></button><button type="button" class="journal-edit-button"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="m15.7 3.3 5 5L8.9 20.1 3 21l.9-5.9L15.7 3.3Zm0 2.8L5.8 16l-.3 2.5L8 18.2l9.9-9.9-2.2-2.2Z"/></svg><span>Edit</span></button>`;
  return `<article class="journal-row${legacyAggregate ? " is-legacy-aggregate" : ""}" data-id="${escapeHtml(session.id)}">
    <div class="journal-entry-info">
      <div class="journal-entry-heading"><span class="journal-method-icon grade-frame ${tool.gradeClass}" aria-description="${escapeHtml(equipmentName)}"><img src="/icon/${tool.icon}.webp" alt=""></span><div><strong>${escapeHtml(locationName)}</strong><small>${sold ? "Sold · " : ""}${escapeHtml(formatDate(sold || session.caughtAt || session.caught_at || session.createdAt || session.created_at))}</small></div></div>
      <div class="journal-setup">${setup.map(value => `<span>${escapeHtml(value)}</span>`).join("")}</div>
      ${notes ? `<p class="journal-session-note"><strong>Note</strong><span>${escapeHtml(notes)}</span></p>` : ""}
    </div>
    <div class="fish-peek${legacyAggregate ? " is-legacy" : ""}"><span class="fish-peek-count"><strong>${number(total)}</strong><small>fish</small></span><div class="fish-peek-icons">${fishDetails}</div></div>
    <div class="journal-values">${values}</div>
    <div class="journal-actions${legacyAggregate ? " is-legacy" : ""}"><button type="button" class="journal-map-button">${locationSuggestionIcon()}<span>Location</span></button>${actions}<button type="button" class="delete-session" aria-label="Delete haul"><svg viewBox="0 0 24 24"><path d="M8 4V2h8v2h5v2H3V4h5Zm-3 4h14l-1 14H6L5 8Zm4 3v8h2v-8H9Zm4 0v8h2v-8h-2Z"/></svg></button></div>
  </article>`;
}

function bindJournalRow(row) {
  if (row.dataset.id === journalRevealId) {
    journalRevealId = null;
    row.classList.add("just-saved");
    requestAnimationFrame(() => {
      if (row.isConnected) row.scrollIntoView({block:"nearest",behavior:"instant"});
    });
  }
  $(".journal-map-button", row).addEventListener("click", () => showJournalSessionOnMap(row.dataset.id));
  $(".journal-sale-button", row)?.addEventListener("click", () => openSalePlanner(row.dataset.id));
  $(".journal-edit-button", row)?.addEventListener("click", () => editSession(row.dataset.id));
  $(".delete-session", row).addEventListener("click", () => deleteSession(row.dataset.id));
}

function showJournalSessionOnMap(id) {
  const session = state.sessions.find(entry => String(entry.id) === String(id));
  if (!session) return;
  const rgb = normalizeRgb(session.zoneRgb ?? session.zone_rgb);
  const x = finiteNumberOrNull(session.point?.x ?? session.pointX ?? session.point_x);
  const y = finiteNumberOrNull(session.point?.y ?? session.pointY ?? session.point_y);
  const point = x != null && y != null ? { x, y, sourceKind: "journal" } : null;
  const knownZone = state.zoneByRgb.get(rgb);
  const zone = knownZone || (Number.isFinite(rgb) ? {
    rgb,
    name: session.zoneName || session.zone_name || "Saved fishing table",
    center: point ? { x, y } : null,
    active: true,
    dataKnown: true,
  } : null);
  if (!zone || (!point && !zone.center)) {
    showToast("This haul has no mapped fishing table.", true);
    return;
  }
  const method = session.method === "harpoon" ? "harpoon" : "rod";
  state.method.map = method;
  $$('[data-method-switch="map"] [data-method]').forEach(button => {
    const active = button.dataset.method === method;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
  applyMapFilters();
  navigate("map");
  window.requestAnimationFrame(() => {
    if (point) focusEvidenceCluster(zone, point);
    else {
      focusZone(zone);
      showToast("Showing the saved fishing table.");
    }
  });
}

function formatDuration(minutes) {
  const n = Number(minutes);
  const hours = Math.floor(n / 60);
  const mins = n % 60;
  if (hours && mins) return `${hours}h ${mins}m`;
  if (hours) return `${hours}h`;
  return `${mins}m`;
}

async function deleteSession(id) {
  if (!window.confirm("Delete this haul from the private journal?")) return;
  try {
    await request(`/api/sessions/${encodeURIComponent(id)}`, { method: "DELETE" });
    await loadSessions(); renderJournal(); showToast("Haul deleted.");
  } catch (error) { showToast(error.message, true); }
}

function refreshEquipmentOptions() {
  const method = state.method.stats;
  const defaults = method === "rod" ? ["Balenos Rod","Triple-Float Rod"] : ["Thin Harpoon","Thick Harpoon","Manos Harpoon"];
  const fromData = state.sessions.filter(session => session.method === method).map(session => session.equipment).filter(Boolean);
  const values = [...new Set([...defaults,...fromData])];
  const current = values.includes(els.statsEquipment.value) ? els.statsEquipment.value : "all";
  const toolLabel = method === "rod" ? "Rod" : "Harpoon";
  els.statsEquipment.value = current;
  els.statsEquipmentLabel.textContent = toolLabel;
  els.statsEquipmentOptions.setAttribute("aria-label", `${toolLabel} filter`);
  els.statsEquipmentOptions.innerHTML = `<button type="button" class="stats-choice tool-choice ${current === "all" ? "is-active" : ""}" data-stats-equipment="all" aria-pressed="${current === "all"}"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 6h16v2H4V6Zm0 5h16v2H4v-2Zm0 5h16v2H4v-2Z"/></svg><span>All</span></button>${values.map(value => {
    const meta = TOOL_ITEMS[value];
    const visual = meta
      ? `<span class="stats-tool-icon grade-frame ${meta.gradeClass}"><img src="/icon/${meta.icon}.webp" alt=""></span><span>${escapeHtml(meta.shortLabel)}</span>`
      : `<span>${escapeHtml(value)}</span>`;
    return `<button type="button" class="stats-choice tool-choice ${current === value ? "is-active" : ""}" data-stats-equipment="${escapeHtml(value)}" aria-pressed="${current === value}" aria-label="${escapeHtml(value)}">${visual}</button>`;
  }).join("")}`;
  $$('[data-stats-equipment]', els.statsEquipmentOptions).forEach(button => button.addEventListener("click", () => {
    els.statsEquipment.value = button.dataset.statsEquipment;
    $$('[data-stats-equipment]', els.statsEquipmentOptions).forEach(other => {
      const active = other === button;
      other.classList.toggle("is-active", active);
      other.setAttribute("aria-pressed", String(active));
    });
    state.statsSelected = null;
    renderStats();
  }));
}

function masteryMatches(value, filter) {
  const mastery = Number(value);
  if (filter === "all") return true;
  if (filter === "0-999") return mastery >= 0 && mastery <= 999;
  if (filter === "1000-1499") return mastery >= 1000 && mastery <= 1499;
  if (filter === "1500-1999") return mastery >= 1500 && mastery <= 1999;
  if (filter === "2000-2499") return mastery >= 2000 && mastery <= 2499;
  if (filter === "2500+") return mastery >= 2500;
  return true;
}

function statsGradeKey(grade) {
  const frame = itemGradeClass(grade);
  if (frame === "grade-prize") return "red";
  if (frame === "grade-rare") return "yellow";
  if (frame === "grade-high-quality") return "blue";
  if (frame === "grade-general") return "green";
  return "other";
}

const STATS_GRADE_DEFINITIONS = Object.freeze([
  { key: "red", label: "Red fish" },
  { key: "yellow", label: "Yellow fish" },
  { key: "blue", label: "Blue fish" },
  { key: "green", label: "Green fish" },
  { key: "other", label: "Other" },
]);



function closeStatsLocationSuggestions() {
  state.statsSuggestionIndex = -1;
  els.statsLocationSuggestions.classList.add("is-hidden");
  els.statsLocation.setAttribute("aria-expanded", "false");
  els.statsLocation.removeAttribute("aria-activedescendant");
}

function setActiveStatsLocationSuggestion(index) {
  const count = state.statsSuggestions.length;
  if (!count) return;
  const normalized = ((index % count) + count) % count;
  state.statsSuggestionIndex = normalized;
  $$(".location-suggestion", els.statsLocationSuggestions).forEach((option, optionIndex) => {
    const active = optionIndex === normalized;
    option.classList.toggle("is-active", active);
    option.setAttribute("aria-selected", String(active));
    if (active) {
      els.statsLocation.setAttribute("aria-activedescendant", option.id);
      option.scrollIntoView({ block: "nearest" });
    }
  });
}

function renderStatsLocationSuggestions(query = els.statsLocation.value, forceOpen = false) {
  const value = String(query || "").trim();
  if (!value) {
    state.statsSuggestions = [];
    closeStatsLocationSuggestions();
    return;
  }
  const groups = captureLocationSuggestionGroups(value);
  const visibleGroups = [
    ["Fishing spots", groups.zones.slice(0, 7)],
    ["Map landmarks", groups.nodes.slice(0, 7)],
  ];
  state.statsSuggestions = visibleGroups.flatMap(([, items]) => items);
  state.statsSuggestionIndex = -1;
  let optionIndex = 0;
  els.statsLocationSuggestions.innerHTML = visibleGroups.filter(([, items]) => items.length).map(([heading, items]) => {
    const options = items.map(item => {
      const index = optionIndex++;
      return `<button id="stats-location-option-${index}" type="button" class="location-suggestion" role="option" aria-selected="false" data-suggestion-index="${index}"><span class="location-suggestion-icon">${locationSuggestionIcon()}</span><span class="location-suggestion-copy"><strong>${escapeHtml(item.label)}</strong><small>${escapeHtml(item.meta)}</small></span></button>`;
    }).join("");
    return `<div class="location-suggestion-group">${heading}</div>${options}`;
  }).join("");
  const shouldOpen = forceOpen && state.statsSuggestions.length > 0;
  els.statsLocationSuggestions.classList.toggle("is-hidden", !shouldOpen);
  els.statsLocation.setAttribute("aria-expanded", String(shouldOpen));
  $$(".location-suggestion", els.statsLocationSuggestions).forEach(option => {
    option.addEventListener("mousedown", event => event.preventDefault());
    option.addEventListener("click", () => selectStatsLocationSuggestion(Number(option.dataset.suggestionIndex)));
    option.addEventListener("pointerenter", () => setActiveStatsLocationSuggestion(Number(option.dataset.suggestionIndex)));
  });
}

function renderStatsLocationSelection() {
  const location = state.statsLocation;
  els.statsLocationClear.classList.toggle("is-hidden", !els.statsLocation.value.trim());
  els.statsLocationMessage.classList.add("is-hidden");
  els.statsLocationMessage.classList.remove("needs-map");
  els.statsLocationMessage.textContent = "";
  if (!location) return;
  els.statsLocationMessage.classList.remove("is-hidden");


  if (location.requiresExactClick || !location.zone) {
    els.statsLocationMessage.classList.add("needs-map");
    els.statsLocationMessage.textContent = "Choose water on the map.";
    return;
  }
  els.statsLocationMessage.textContent = `Fishing table: ${location.zone.name}`;
}

function commitStatsLocation(location, updateInput = true) {
  state.statsLocation = location || null;
  if (updateInput && location) els.statsLocation.value = location.inputValue || location.locationName || location.zone?.name || "";
  state.statsSelected = null;
  renderStatsLocationSelection();
  renderStats();
  return state.statsLocation;
}

function selectStatsLocationSuggestion(index) {
  const suggestion = state.statsSuggestions[index];
  if (!suggestion) return;
  els.statsLocation.value = suggestion.label;
  closeStatsLocationSuggestions();
  const location = suggestion.type === "zone"
    ? { type: "zone", inputKey: captureInputKey(suggestion.label), inputValue: suggestion.label, locationName: suggestion.value.name, node: null, zone: suggestion.value }
    : nodeLocation(suggestion.label, suggestion.value);
  commitStatsLocation(location, false);
  if (!location.zone) beginStatsMapSelection();
}

function onStatsLocationInput() {
  const inputValue = els.statsLocation.value;
  const location = state.statsLocation?.inputKey === captureInputKey(inputValue)
    ? state.statsLocation
    : locationFromName(inputValue);
  commitStatsLocation(location, false);
  renderStatsLocationSuggestions(inputValue, true);
}

function onStatsLocationKeydown(event) {
  if (event.key === "ArrowDown" || event.key === "ArrowUp") {
    event.preventDefault();
    if (els.statsLocationSuggestions.classList.contains("is-hidden")) renderStatsLocationSuggestions(els.statsLocation.value, true);
    const delta = event.key === "ArrowDown" ? 1 : -1;
    const start = state.statsSuggestionIndex < 0 ? (delta > 0 ? 0 : state.statsSuggestions.length - 1) : state.statsSuggestionIndex + delta;
    setActiveStatsLocationSuggestion(start);
    return;
  }
  if (event.key === "Enter") {
    const exactIndex = state.statsSuggestions.findIndex(item => item.label.toLowerCase() === els.statsLocation.value.trim().toLowerCase());
    const choice = state.statsSuggestionIndex >= 0 ? state.statsSuggestionIndex : exactIndex;
    if (choice >= 0) {
      event.preventDefault();
      selectStatsLocationSuggestion(choice);
    }
    return;
  }
  if (event.key === "Escape") closeStatsLocationSuggestions();
}

function clearStatsLocation() {
  state.statsLocation = null;
  state.statsSelected = null;
  els.statsLocation.value = "";
  closeStatsLocationSuggestions();
  renderStatsLocationSelection();
  renderStats();
  els.statsLocation.focus();
}

function beginStatsMapSelection() {
  closeStatsLocationSuggestions();
  const location = state.statsLocation;
  const node = location?.type === "node" ? location : null;
  chooseCapturePointOnMap(node, location?.point || node?.anchor || location?.zone?.center || null, "stats");
}

function statsLocationMatchesSession(session) {
  const location = state.statsLocation;
  if (!location?.zone) return true;
  const selectedRgb = normalizeRgb(location.zone.rgb);
  const sessionRgb = normalizeRgb(session.zoneRgb ?? session.zone_rgb);
  if (Number.isFinite(selectedRgb) && Number.isFinite(sessionRgb)) return selectedRgb === sessionRgb;
  const selectedName = normalizeSearchText(location.zone.name || location.locationName);
  const sessionName = normalizeSearchText(session.zoneName || session.zone_name || session.locationName || session.location_name);
  return Boolean(selectedName && sessionName && selectedName === sessionName);
}

function buildPersonalStats() {
  const method = state.method.stats;
  const profileId = els.statsProfile.value;
  const style = els.statsStyle.value;
  const equipment = els.statsEquipment.value;
  const mastery = els.statsMastery.value;
  const resource = els.statsResource.value;
  const filtered = state.sessions.filter(session => {
    if (isLegacyAggregateSession(session)) return false;
    if (session.method !== method) return false;
    if (profileId !== "all" && String(session.profileId || session.profile_id || session.setupId || session.setup_id || "") !== profileId) return false;
    if (style !== "all" && session.style !== style) return false;
    if (equipment !== "all" && session.equipment !== equipment) return false;
    if (!masteryMatches(session.mastery, mastery)) return false;
    if (!statsLocationMatchesSession(session)) return false;
    const sessionResource = session.resourceLevel || session.resource_level || "unrecorded";
    if (resource !== "all" && sessionResource !== resource) return false;
    return true;
  });
  const bySpot = new Map();
  for (const session of filtered) {
    const rgb = normalizeRgb(session.zoneRgb ?? session.zone_rgb);
    const zoneName = String(session.zoneName || session.zone_name || "Fishing table");
    const locationName = String(session.locationName || session.location_name || zoneName).trim() || zoneName;
    const tableKey = Number.isFinite(rgb) ? String(rgb) : zoneName.toLowerCase();
    const keepFrom = captureKeepFrom(session);
    const key = `${tableKey}|${locationName.toLowerCase()}|${keepFrom}`;
    if (!bySpot.has(key)) bySpot.set(key, { key, rgb, keepFrom, canCompareGrades:keepFrom === "all", name: locationName, tableName: zoneName, depth: session.depth || depthKey({name:zoneName}), sessions: 0, totalFish: 0, totalValue: 0, unknownPriceFish: 0, totalMinutes: 0, timedFish: 0, timedGradeCounts: new Map(), resourceLevels: new Set(), catches: new Map() });
    const spot = bySpot.get(key);
    spot.sessions += 1;
    const catches = sessionCatches(session);
    const sessionFish = catches.reduce((sum,item) => sum + item.count,0);
    spot.totalFish += sessionFish;
    const value = fishValueSummary(catches);
    spot.totalValue += value.knownSubtotal;
    spot.unknownPriceFish += value.unknownFish;
    spot.resourceLevels.add(session.resourceLevel || session.resource_level || "unrecorded");
    const duration = Number((session.durationMinutes ?? session.duration_minutes) || 0);
    if (duration > 0) {
      spot.totalMinutes += duration;
      spot.timedFish += sessionFish;
      catches.forEach(item => {
        const grade = statsGradeKey(item.grade);
        spot.timedGradeCounts.set(grade, (spot.timedGradeCounts.get(grade) || 0) + item.count);
      });
    }
    for (const item of catches) {
      if (!spot.catches.has(item.itemId)) spot.catches.set(item.itemId, { itemId:item.itemId, name:item.name, count:0, price:item.price, grade:item.grade });
      spot.catches.get(item.itemId).count += item.count;
    }
  }
  return [...bySpot.values()].filter(spot => spot.totalFish > 0).map(spot => {
    spot.fish = [...spot.catches.values()].sort((a,b) => b.count - a.count || a.name.localeCompare(b.name)).map(item => ({ ...item, per100: item.count / spot.totalFish * 100, percentage: item.count / spot.totalFish * 100 }));
    spot.valuePer100 = spot.unknownPriceFish ? null : spot.totalValue / spot.totalFish * 100;
    spot.fishPerHour = spot.totalMinutes > 0 ? spot.timedFish / spot.totalMinutes * 60 : null;
    spot.hoursPer100 = spot.totalMinutes > 0 && spot.timedFish > 0 ? (spot.totalMinutes / spot.timedFish * 100) / 60 : null;
    spot.grades = STATS_GRADE_DEFINITIONS.map(definition => {
      const count = spot.fish.filter(item => statsGradeKey(item.grade) === definition.key).reduce((sum, item) => sum + item.count, 0);
      const timedCount = spot.timedGradeCounts.get(definition.key) || 0;
      return {
        ...definition,
        count,
        percentage: spot.canCompareGrades ? count / spot.totalFish * 100 : null,
        perHour: spot.totalMinutes > 0 ? timedCount / spot.totalMinutes * 60 : null,
      };
    });
    spot.resourceSummary = spot.resourceLevels.size === 1 ? resourceLabel([...spot.resourceLevels][0]) : "Mixed resources";
    return spot;
  }).sort((a,b) => b.totalFish - a.totalFish || a.name.localeCompare(b.name));
}

function renderStats() {
  const spots = buildPersonalStats();
  if (!spots.length) {
    els.statsList.innerHTML = `<div class="surface empty-state"><div class="empty-chart"><i></i><i></i><i></i></div><strong>No matching catches yet</strong><p>Every saved tank contributes by fish count, including tanks sold before 100/100.</p><button class="primary-button small" data-stats-add style="margin-top:16px">Add a haul</button></div>`;
    $("[data-stats-add]", els.statsList).addEventListener("click", beginNewHaul);
    els.statsDetail.innerHTML = `<div class="empty-state compact"><div class="empty-chart"><i></i><i></i><i></i></div><strong>Nothing to inspect yet</strong><p>Adjust the filters or add a matching haul.</p></div>`;
    return;
  }
  if (!spots.some(spot => spot.key === state.statsSelected)) state.statsSelected = null;
  els.statsList.innerHTML = spots.map(spot => {
    const waterLabel = depthLabel(spot.depth);
    const info = [
      `${number(spot.totalFish)} fish`,
      `${number(spot.sessions)} ${spot.sessions === 1 ? "haul" : "hauls"}`,
      spot.totalMinutes ? formatDuration(spot.totalMinutes) : null,
      keepFromLabel(spot.keepFrom),
      spot.resourceSummary !== "Not recorded" ? spot.resourceSummary : null,
      normalizeSearchText(spot.name).includes(normalizeSearchText(waterLabel)) ? null : waterLabel,
    ].filter(Boolean).join(" &middot; ");
    return `<button class="stats-row ${spot.key === state.statsSelected ? "is-active" : ""}" data-key="${escapeHtml(spot.key)}">
      <span class="stats-spot"><strong>${escapeHtml(spot.name)}</strong><small>${info}</small></span>
      <span class="stats-fishes">${spot.fish.slice(0,5).map(item => `<span class="stats-fish" aria-description="${escapeHtml(item.name)}"><span class="stats-fish-icon grade-frame ${itemGradeClass(item.grade)}"><img src="/icon/${item.itemId}.webp" alt=""><b>${number(item.per100,1)}</b></span></span>`).join("")}</span>
      <span class="stats-value"><span class="stats-value-metric"><strong>${silverOrUnknown(spot.valuePer100)}</strong><small>Base value / 100${spot.unknownPriceFish ? " · incomplete" : ""}</small></span><span class="stats-value-metric is-time"><strong>${spot.hoursPer100 != null ? formatDuration(Math.round(spot.hoursPer100 * 60)) : "&mdash;"}</strong><small>${spot.canCompareGrades ? "Time for 100 fish" : "Time for 100 kept"}</small></span></span>
    </button>`;
  }).join("");
  $$(".stats-row", els.statsList).forEach(row => row.addEventListener("click", () => { state.statsSelected = row.dataset.key; renderStats(); }));
  const selected = spots.find(spot => spot.key === state.statsSelected);
  if (selected) renderStatsDetail(selected);
  else els.statsDetail.innerHTML = `<div class="empty-state compact"><div class="empty-chart"><i></i><i></i><i></i></div><strong>Choose a fishing spot</strong><p>Its grade mix and catch pace will appear here.</p></div>`;
}

function renderStatsDetail(spot) {
  const gradeByKey = new Map((spot.grades || []).map(grade => [grade.key,grade]));
  const focusGrades = [gradeByKey.get("red"),gradeByKey.get("yellow")].filter(Boolean);
  const visibleGrades = (spot.grades || []).filter(grade => grade.count > 0);
  els.statsDetail.innerHTML = `<div class="stats-detail-header">
    <h2>${escapeHtml(spot.name)}</h2><p>${number(spot.totalFish)} kept &middot; ${number(spot.sessions)} ${spot.sessions === 1 ? "haul" : "hauls"}${spot.totalMinutes ? ` &middot; ${formatDuration(spot.totalMinutes)}` : ""}</p>
    <p class="stats-discard-note">${keepFromLabel(spot.keepFrom)}</p>
  </div><div class="grade-insights">${spot.canCompareGrades ? `    <div class="grade-focus-grid">${focusGrades.map(grade => `<article class="grade-focus-card ${grade.key}">
      <header><span></span><strong>${escapeHtml(grade.label)}</strong></header>
      <div class="grade-focus-values"><strong>${number(grade.percentage,1)}%</strong><span><b>${grade.perHour != null ? number(grade.perHour,2) : "&mdash;"}</b><small>${grade.perHour != null ? "per hour" : "no time"}</small></span></div>
      <p>${number(grade.count)} of ${number(spot.totalFish)} retained</p>
    </article>`).join("")}</div>
    <section class="grade-composition">
      <div class="grade-composition-heading"><strong>Catch composition</strong><span>${spot.totalMinutes ? `${number(spot.fishPerHour,1)} fish / hour` : "No time recorded"}</span></div>
      <div class="grade-composition-bar" aria-label="Catch composition">${visibleGrades.map(grade => `<i class="${grade.key}" style="width:${grade.percentage}%" aria-description="${escapeHtml(grade.label)} ${number(grade.percentage,1)}%"></i>`).join("")}</div>
      <div class="grade-legend">${visibleGrades.map(grade => `<span class="${grade.key}"><i></i><b>${escapeHtml(grade.label)}</b><strong>${number(grade.percentage,1)}%</strong></span>`).join("")}</div>
    </section>
` : `<div class="stats-kept-list" aria-label="Kept fish">${spot.fish.map(item => `<div class="stats-kept-fish"><img class="grade-frame ${itemGradeClass(item.grade)}" src="/icon/${item.itemId}.webp" alt=""><strong>${escapeHtml(item.name)}</strong><b>×${number(item.count)}</b></div>`).join("")}</div>`}
    <div class="grade-time-summary"><span><small>Timed fishing</small><strong>${spot.totalMinutes ? formatDuration(spot.totalMinutes) : "&mdash;"}</strong></span><span><small>${spot.canCompareGrades ? "Catch pace" : "Kept / hour"}</small><strong>${spot.fishPerHour != null ? `${number(spot.fishPerHour,1)} / hour` : "&mdash;"}</strong></span><span><small>${spot.canCompareGrades ? "Time for 100 fish" : "Time for 100 kept"}</small><strong>${spot.hoursPer100 != null ? formatDuration(Math.round(spot.hoursPer100 * 60)) : "&mdash;"}</strong></span></div>
  </div>`;
}

function bindStatsFilters() {
  $$('[data-stats-style]').forEach(button => button.addEventListener("click", () => {
    els.statsStyle.value = button.dataset.statsStyle;
    $$('[data-stats-style]').forEach(other => {
      const active = other === button;
      other.classList.toggle("is-active", active);
      other.setAttribute("aria-pressed", String(active));
    });
    state.statsSelected = null;
    renderStats();
  }));
  [els.statsProfile, els.statsMastery, els.statsResource].forEach(control => control.addEventListener("change", () => { state.statsSelected = null; renderStats(); }));
  els.statsLocation.addEventListener("input", onStatsLocationInput);
  els.statsLocation.addEventListener("focus", () => renderStatsLocationSuggestions(els.statsLocation.value, true));
  els.statsLocation.addEventListener("keydown", onStatsLocationKeydown);
  els.statsLocationClear.addEventListener("click", clearStatsLocation);
  els.statsLocationMap.addEventListener("click", beginStatsMapSelection);
  document.addEventListener("pointerdown", event => {
    if (!els.statsLocationCombobox.contains(event.target)) closeStatsLocationSuggestions();
  });
}

/* Inline session history. Dates remain local text until validated; saved times stay UTC. */
(function (scope) {
  'use strict';
  const clone = value => value == null ? null : JSON.parse(JSON.stringify(value));
  const pad = n => String(n).padStart(2, '0');
  function localValue(iso) {
    const d = new Date(iso);
    return `${d.getFullYear()}-${pad(d.getMonth()+1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
  }
  function field(iso) { return iso ? { original: iso, initial: localValue(iso), value: localValue(iso) } : null; }
  function readTime(input) {
    // Preserve seconds and the original offset in a repeated DST hour when unchanged.
    if (input.value === input.initial) return input.original;
    const parsed = new Date(input.value);
    if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(input.value) || !Number.isFinite(parsed.getTime()) || localValue(parsed.toISOString()) !== input.value) {
      throw Error('Choose a valid date and time.');
    }
    return parsed.toISOString();
  }
  function draftOf(record) {
    return { record: clone(record), start: field(record.startedAt), end: field(record.endedAt),
      breaks: record.breaks.map(b => ({ start: field(b.startedAt), end: field(b.endedAt) })) };
  }
  function readDraft(draft, now = Date.now()) {
    const record = clone(draft.record);
    record.startedAt = readTime(draft.start);
    record.endedAt = draft.end ? readTime(draft.end) : null;
    record.breaks = draft.breaks.map(b => ({ startedAt: readTime(b.start), endedAt: b.end ? readTime(b.end) : null }))
      .sort((a,b) => Date.parse(a.startedAt)-Date.parse(b.startedAt));
    const start = Date.parse(record.startedAt), end = record.endedAt ? Date.parse(record.endedAt) : now;
    if (start > end || end > now) throw Error('Keep session times in the past, with Stop after Start.');
    let previous = start;
    for (const b of record.breaks) {
      const left = Date.parse(b.startedAt), right = b.endedAt ? Date.parse(b.endedAt) : end;
      if (left < previous || right < left || right > end) throw Error('Breaks must stay inside the session and cannot overlap.');
      previous = right;
    }
    return record;
  }
  function addBreak(draft, now = Date.now()) {
    const record = readDraft(draft, now), end = record.endedAt || new Date(now).toISOString();
    let start = record.startedAt, finish = end;
    for (const b of record.breaks) {
      if (Date.parse(b.startedAt) > Date.parse(start)) { finish = b.startedAt; break; }
      start = b.endedAt || end;
    }
    if (Date.parse(start) >= Date.parse(finish)) throw Error('There is no free time left for another break.');
    start = new Date(Math.max(Date.parse(start), Date.parse(finish) - 15*60000)).toISOString();
    const added = { start: field(start), end: field(finish) };
    draft.breaks.push(added);
    draft.breaks.sort((a,b) => Date.parse(readTime(a.start))-Date.parse(readTime(b.start)));
    return draft.breaks.indexOf(added);
  }
  function totals(record, now = Date.now()) {
    const start = Date.parse(record.startedAt), end = record.endedAt ? Date.parse(record.endedAt) : now;
    const away = record.breaks.reduce((sum,b) => sum+Math.max(0,(b.endedAt ? Date.parse(b.endedAt) : end)-Date.parse(b.startedAt)),0);
    return { start, end, away, fishing: Math.max(0,end-start-away) };
  }
  function create(root, options) {
    const q = selector => root.querySelector(selector), all = selector => [...root.querySelectorAll(selector)];
    const dateTime = fishingDateTimeUi;
    const duration = ms => { const m = Math.max(0, Math.round(ms/60000)); return m >= 60 ? `${Math.floor(m/60)}h ${m%60}m` : `${m}m`; };
    const dateLabel = value => new Date(value+'T12:00').toLocaleDateString([], { day:'numeric',month:'short',year:'numeric' });
    let current = null, latest = {}, draft = null, snapshot = null, active = 'start', endpoint = 'start';
    let stage = 'hour', month = null, signature = '', clockStage = '', handAngle = null, saving = false;
    let returnFocus = null;
    const opened = () => Boolean(draft);
    const selected = () => active === 'start' ? draft.start : active === 'end' ? draft.end : draft.breaks[Number(active)][endpoint];
    const parts = () => { const [date,time] = selected().value.split('T'); const [hour,minute] = time.split(':').map(Number); return {date,hour,minute}; };
    const frozen = () => saving || latest.busy;
    function showError(error) { q('.dt-error').textContent = error.message; q('.dt-error').hidden = false; }
    function setPart(key, value) {
      const p = parts(); p[key] = value;
      selected().value = `${p.date}T${pad(p.hour)}:${pad(p.minute)}`;
    }
    function updateSummary() {
      let record;
      try { record = draft ? readDraft(draft) : current; q('.dt-error').hidden = true; }
      catch (error) { showError(error); }
      const view = draft || (current && draftOf(current)); if (!view) return;
      const stamp = f => f ? f.value.slice(11) : 'Now';
      const title = (label,f) => f && f.value.slice(0,10) !== view.start.value.slice(0,10) ? `${label} · ${dateLabel(f.value.slice(0,10))}` : label;
      const entries = [{id:'start',label:'Started',time:stamp(view.start),enabled:true},
        {id:'end',label:title(view.end?'Stopped':'Still fishing',view.end),time:view.end?stamp(view.end):'Now',enabled:Boolean(view.end)},
        ...view.breaks.map((b,i)=>({id:String(i),label:title(`Break ${i+1}`,b.start),time:stamp(b.start)+'–'+stamp(b.end),enabled:true}))];
      if (!view.end && view.breaks.at(-1)?.end === null) entries[1].label = 'Paused';
      const nextSignature = entries.map(e=>e.id).join('|');
      if (signature !== nextSignature) {
        q('.ds-events').replaceChildren(...entries.map(item=>{
          const b = document.createElement('button'); b.type='button'; b.className='ds-event'; b.dataset.event=item.id;
          b.append(document.createElement('span'),document.createElement('strong'));
          b.addEventListener('click',()=>switchTo(item.id)); return b;
        })); signature=nextSignature;
      }
      all('.ds-event').forEach((b,i)=>{const item=entries[i];b.querySelector('span').textContent=item.label;b.querySelector('strong').textContent=item.time;
        b.setAttribute('aria-label',`${item.label}, ${item.time}`);b.setAttribute('aria-pressed',String(opened()&&active===item.id));b.disabled=frozen()||!item.enabled;});
      q('.ds-add').disabled=frozen();
      const t = record && totals(record);
      q('.ds-fishing-total').textContent = t ? duration(t.fishing) : '—'; q('.ds-break-total').textContent = t ? duration(t.away) : '—';
      if (!opened() && t) {
        let cursor=t.start; const spans=[];
        const add=(from,to,gap)=>{if(to<=from)return;const s=document.createElement('span');s.style.flexGrow=String(to-from);s.classList.toggle('pause',gap);spans.push(s);};
        for(const b of record.breaks){const left=Date.parse(b.startedAt),right=b.endedAt?Date.parse(b.endedAt):t.end;add(cursor,left,false);add(left,right,true);cursor=right;}
        add(cursor,t.end,false);q('.ds-track').replaceChildren(...spans);
        q('.ds-timeline').setAttribute('aria-label',`${duration(t.fishing)} fishing, ${duration(t.away)} breaks`);
      }
      if (!opened()) return;
      const b = /^\d+$/.test(active) ? draft.breaks[Number(active)] : null;
      q('.ds-editing').textContent=entries.find(e=>e.id===active)?.label || 'Started';
      q('.ds-endpoints').hidden=!b; q('.ds-remove').hidden=!b; q('.ds-remove').disabled=frozen()||!b?.end;
      all('[data-endpoint]').forEach(button=>{const key=button.dataset.endpoint;button.disabled=frozen()||!b?.[key];button.setAttribute('aria-pressed',String(endpoint===key));button.querySelector('span').textContent=b?stamp(b[key]):'';});
      q('.ds-selected-date').textContent=dateLabel(parts().date);
      q('.ds-discard').hidden=Boolean(snapshot.context); q('.ds-discard').disabled=frozen();
    }
    function begin() {
      if (draft || !current || frozen()) return;
      draft=draftOf(current);snapshot={...latest};returnFocus=document.activeElement;
      root.classList.remove('is-collapsed');options.onEditing?.(true);
    }
    function switchTo(id,part='start') {
      if(frozen())return;begin();if(!draft)return;
      active=id;endpoint=part;
      const p=parts();month=new Date(Number(p.date.slice(0,4)),Number(p.date.slice(5,7))-1,1);stage='hour';
      render();
    }
    function showPane(pane) {cancelSessionDial();root.classList.toggle('time-pane',pane==='time');all('[data-pane]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.pane===pane)));}
    function renderCalendar() {
      const p=parts(), now=new Date(),today=localValue(now).slice(0,10);
      q('.dt-month').textContent=month.toLocaleDateString([], {month:'long',year:'numeric'});
      const nodes=[];
      for(const cell of dateTime.days(localValue(month).slice(0,7))){
        const value=cell.key,b=document.createElement('button');
        b.type='button';b.className='dt-day';b.textContent=cell.day;b.classList.toggle('other',cell.outside);b.classList.toggle('today',value===today);
        b.disabled=frozen()||value>today;b.setAttribute('aria-label',dateLabel(value));b.setAttribute('aria-pressed',String(value===p.date));
        b.addEventListener('click',()=>{setPart('date',value);month=new Date(Number(value.slice(0,4)),Number(value.slice(5,7))-1,1);showPane('time');render();});nodes.push(b);
      }
      q('.dt-days').replaceChildren(...nodes);
      q('.dt-next').disabled=frozen()||month.getFullYear()>now.getFullYear()||(month.getFullYear()===now.getFullYear()&&month.getMonth()>=now.getMonth());
      q('.dt-day-caption').textContent=new Date(p.date+'T12:00').toLocaleDateString([], {weekday:'long',day:'numeric',month:'long'});
    }
    function renderClock() {
      const p=parts();
      if(document.activeElement!==q('.dt-hours'))q('.dt-hours').value=pad(p.hour);
      if(document.activeElement!==q('.dt-minutes'))q('.dt-minutes').value=pad(p.minute);
      q('.dt-hours').classList.toggle('active',stage==='hour');q('.dt-minutes').classList.toggle('active',stage==='minute');
    all('[data-stage]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.stage===stage)));
      q('.dt-dial').setAttribute('aria-label',stage==='hour'?'Choose an hour':'Choose a minute');q('.dt-adjust-unit').textContent=stage==='hour'?'1 hour':'1 minute';
      q('[data-session-periods]').hidden=stage!=='hour';q('.dt-adjust').hidden=stage!=='minute';
      all('[data-session-period]').forEach(b=>{b.disabled=frozen();b.setAttribute('aria-pressed',String(Number(b.dataset.sessionPeriod)===Math.floor(p.hour/12)*12));});
      if(clockStage!==stage){
        const nodes=dateTime.ticks(stage).map(({value,label,x,y})=>{
          const b=document.createElement('button');b.type='button';b.className='dt-number fishing-clock-number';b.textContent=label;
          b.style.left=x+'%';b.style.top=y+'%';b.dataset.clockValue=String(value);b.setAttribute('aria-label',`${stage==='hour'?'Hour':'Minute'} ${label}`);
          b.addEventListener('click',e=>{if(e.detail!==0||frozen())return;setPart(stage,stage==='hour'?Math.floor(parts().hour/12)*12+value:value);if(stage==='hour')stage='minute';renderClock();updateSummary();});return b;
        });
        q('.dt-numbers').replaceChildren(...nodes);if(clockStage)dateTime.animate(q('.dt-numbers'));clockStage=stage;
      }
      const selected=stage==='hour'?p.hour%12:p.minute;
      all('.dt-number').forEach(b=>{b.disabled=frozen();b.setAttribute('aria-pressed',String(Number(b.dataset.clockValue)===selected));});
      handAngle=dateTime.angle(handAngle,selected,stage);q('.dt-hand').style.setProperty('--angle',handAngle+'deg');
    }

    function render() {
      root.hidden=!current;root.classList.toggle('is-collapsed',!opened());
      all('.dt-panels input,.dt-panels button,.dt-actions button,.dt-prev,.dt-today,[data-pane]').forEach(b=>b.disabled=frozen());
      root.setAttribute('aria-busy',String(frozen()));
      if(opened()){renderCalendar();renderClock();}updateSummary();
    }
    function reset(restoreFocus=true) {
      cancelSessionDial();
      draft=null;snapshot=null;active='start';endpoint='start';root.classList.add('is-collapsed');q('.dt-error').hidden=true;
      options.onEditing?.(false);render();if(restoreFocus&&returnFocus?.isConnected)returnFocus.focus();
    }
    async function save() {
      if(frozen()||!draft)return;
      let failure = null;
      try {
        for(const [selector,key,max] of [['.dt-hours','hour',23],['.dt-minutes','minute',59]]){
          const value=q(selector).value;if(!/^\d{1,2}$/.test(value)||Number(value)>max)throw Error('Enter a valid time.');setPart(key,Number(value));
        }
        const next=readDraft(draft);saving=true;render();
        if(await options.onSave(next,snapshot)){saving=false;reset();}
      }catch(error){failure=error;}
      finally{saving=false;render();if(failure)showError(failure);}
    }

    all('[data-session-period]').forEach(b=>b.addEventListener('click',()=>{if(frozen())return;setPart('hour',parts().hour%12+Number(b.dataset.sessionPeriod));renderClock();updateSummary();}));
    q('.dt-prev').addEventListener('click',()=>{month.setMonth(month.getMonth()-1);renderCalendar();});q('.dt-next').addEventListener('click',()=>{month.setMonth(month.getMonth()+1);renderCalendar();});
    q('.dt-today').addEventListener('click',()=>{const now=new Date();setPart('date',localValue(now).slice(0,10));month=new Date(now.getFullYear(),now.getMonth(),1);showPane('time');render();});
    all('[data-stage]').forEach(b=>b.addEventListener('click',()=>{stage=b.dataset.stage;renderClock();}));all('[data-pane]').forEach(b=>b.addEventListener('click',()=>showPane(b.dataset.pane)));
    function adjust(step) {const p=parts(),limit=stage==='hour'?24:60;setPart(stage,(p[stage]+step+limit)%limit);renderClock();updateSummary();}
    for(const [selector,key,max] of [['.dt-hours','hour',23],['.dt-minutes','minute',59]]){
      const input=q(selector);
      input.addEventListener('focus',()=>{stage=key;renderClock();input.select();});
      input.addEventListener('input',()=>{if(/^\d{1,2}$/.test(input.value)&&Number(input.value)<=max){setPart(key,Number(input.value));renderClock();updateSummary();}else showError(Error('Enter a valid time.'));});
      input.addEventListener('change',()=>{if(!/^\d{1,2}$/.test(input.value)||Number(input.value)>max)input.value=pad(parts()[key]);else{setPart(key,Number(input.value));input.value=pad(parts()[key]);}renderClock();updateSummary();});
      input.addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();input.blur();}else if(e.key==='ArrowUp'||e.key==='ArrowDown'){e.preventDefault();adjust(e.key==='ArrowUp'?1:-1);input.value=pad(parts()[key]);}});
    }
    const dial=q('.dt-dial');
    dial.tabIndex = -1;
    const cancelSessionDial = bindFishingDial(dial, {
      stage: () => opened() && !frozen() && stage,
      value: unit => unit === 'hour' ? parts().hour % 12 : parts().minute,
      select(unit, value) {
        setPart(unit, unit === 'hour' ? Math.floor(parts().hour/12)*12 + value : value);
        renderClock();
        updateSummary();
      },
      advance() {
        stage = 'minute';
        renderClock();
        q('.dt-minutes').focus({preventScroll:true});
      },
    });
    all('[data-adjust]').forEach(b=>b.addEventListener('click',()=>adjust(Number(b.dataset.adjust))));
    q('.dt-done').addEventListener('click',save);q('.dt-cancel').addEventListener('click',()=>{if(!frozen())reset();});
    all('[data-endpoint]').forEach(b=>b.addEventListener('click',()=>switchTo(active,b.dataset.endpoint)));
    q('.ds-add').addEventListener('click',()=>{begin();try{const index=addBreak(draft);switchTo(String(index));}catch(error){showError(error);}});
    q('.ds-remove').addEventListener('click',()=>{const i=Number(active);if(!draft.breaks[i]?.end)return;draft.breaks.splice(i,1);switchTo('start');});
    q('.ds-discard').addEventListener('click',async()=>{if(frozen())return;if(!window.confirm('Discard this session and its times? Your saved hauls stay unchanged.'))return;saving=true;render();try{if(await options.onDiscard(snapshot)){saving=false;reset();}}finally{saving=false;render();}});
    root.addEventListener('keydown',e=>{if(e.key==='Escape'&&opened()&&!frozen()){e.stopPropagation();reset();}});
    return { isOpen:opened, focusSave:()=>q('.dt-done'), open:()=>switchTo('start'),
      update(record,context){if(draft&&(context.context!==latest.context||record?.id!==current?.id))reset(false);current=clone(record);latest={...context};render();},
      reset:()=>reset(false) };
  }
  const api={create,localValue,field,readTime,draftOf,readDraft,addBreak,totals};
  if(typeof module!=='undefined'&&module.exports)module.exports=api;else scope.BslSessionEditor=api;
})(globalThis);

/* End inline session editor. */

function createFishingActivity() {
  const el = id => document.getElementById(id);
  const clone = value => value == null ? null : JSON.parse(JSON.stringify(value));
  let envelope = null, edited = null, original = null, busy = false;
  let clearRevision = null, clearAction = "unknown";
  const current = () => state.editingSessionId ? edited : envelope?.session;
  const paused = record => Boolean(record?.breaks?.length && !record.breaks.at(-1).endedAt && !record.endedAt);
  const clock = value => new Date(value).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', hour12: false });
  const day = value => new Date(value).toLocaleDateString([], { day: 'numeric', month: 'short', year: 'numeric' });
  const duration = ms => { const m = Math.max(0, Math.floor(ms / 60000)); return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`; };
  function totals(record, now = Date.now()) {
    const start = Date.parse(record.startedAt), end = record.endedAt ? Date.parse(record.endedAt) : now;
    const away = record.breaks.reduce((sum, b) => sum + Math.max(0, (b.endedAt ? Date.parse(b.endedAt) : end) - Date.parse(b.startedAt)), 0);
    return { start, end, away, fishing: Math.max(0, end - start - away) };
  }
  function renderUnknownAction() {
    const available = Boolean(!state.editingSessionId && envelope?.session);
    if (!available || editor.isOpen() || clearRevision !== envelope.revision) clearRevision = null;
    const confirming = clearRevision != null;
    el('recordUnknown').hidden = !available || confirming;
    el('recordUnknown').disabled = busy || editor.isOpen();
    el('recordCancel').hidden = !available || confirming;
    el('recordCancel').disabled = busy || editor.isOpen();
    const cancelling = clearAction === 'cancel';
    el('recordClearMessage').textContent = cancelling ? 'Cancel this fishing session? Your catch stays here.' : 'Clear session times? You can still save your catch.';
    el('recordClearTimes').textContent = cancelling ? 'Cancel session' : 'Clear times';
    el('recordKeepTimes').textContent = cancelling ? 'Keep session' : 'Cancel';
    el('recordClearPanel').hidden = !confirming;
    el('recordClearTimes').disabled = el('recordKeepTimes').disabled = busy;
  }
  function render() {
    const record = current(), done = Boolean(record?.endedAt), onBreak = paused(record);
    const manual = !record;
    el('haulTimeMode').parentElement.classList.toggle('session-time-hidden', !manual);
    el('haulDurationPanel').classList.toggle('session-time-hidden', !manual);
    el('haulRangePanel').classList.toggle('session-time-hidden', !manual);
    el('fishingSessionCard').hidden = Boolean(state.editingSessionId && !record);
    el('recordEmpty').hidden = Boolean(record);

    el('recordStart').hidden = Boolean(record);
    el('recordPause').hidden = !record || done;
    el('recordStop').hidden = !record || done;
    el('recordSaveHint').hidden = !done;
    el('recordSaveHint').textContent = state.editingSessionId && JSON.stringify(edited) === JSON.stringify(original) ? 'Saved with this haul' : 'Save with your haul';
    const status = el('recordStatus');
    status.textContent = !record ? 'Ready' : done ? 'Stopped' : onBreak ? 'Paused' : 'Fishing';
    status.className = `record-status${done || !record ? ' stopped' : onBreak ? ' paused' : ''}`;
    el('recordPause').innerHTML = `<span class="${onBreak ? 'control-play' : 'control-pause'}" aria-hidden="true"></span><span>${onBreak ? 'Continue' : 'Pause'}</span>`;
    for (const id of ['recordStart','recordPause','recordStop']) el(id).disabled = busy || !envelope || editor.isOpen();
    editor.update(record, { revision: envelope?.revision, context: state.editingSessionId || null, busy });
    renderUnknownAction();
    if (!record) { el('recordDate').textContent = ''; return; }
    el('recordDate').textContent = day(record.startedAt);
  }

  async function load() {
    const latest = await request('/api/fishing-activity');
    if (!envelope || latest.revision >= envelope.revision) envelope = latest;
    render();
  }
  async function change(action, session = null, revision = envelope?.revision) {
    if (busy || !envelope) return false;
    busy = true; render();
    try {
      envelope = await request('/api/fishing-activity', { method: 'PUT', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ revision, action, session }) });
      return true;
    } catch (error) {
      showToast(error.message || 'Could not save the session. Try again.', true);
      // Refresh a stale revision without replacing the user's editor inputs.
      try { await load(); } catch {}
      return false;
    } finally {
      busy = false; render();
    }
  }
  function capture() {
    if (editor.isOpen()) return { error: 'Save or cancel the time changes first.', focus: editor.focusSave() };
    if (clearRevision != null) return { error: clearAction === 'cancel' ? 'Cancel or keep this session before saving.' : 'Clear or keep the session times before saving.', focus: el('recordClearTimes') };
    const record = current();
    if (!record) return null;
    if (!record.endedAt) return { error: 'Stop the session before saving the haul.', focus: el('recordStop') };
    const t = totals(record);
    if (t.fishing <= 0) return { error: 'The session needs some fishing time.', focus: el('recordStart') };
    const minutes = Math.max(1, Math.round(t.fishing / 60000));
    return { startedAt: record.startedAt, endedAt: record.endedAt, caughtAt: record.endedAt,
      durationMinutes: minutes, excludedMinutes: Math.max(0, Math.round((t.end - t.start) / 60000) - minutes) };
  }
  function saveFields() {
    if (state.editingSessionId) return edited ? { activity: edited, activityOriginal: original } : {};
    return envelope?.session ? { activityRevision: envelope.revision, activityId: envelope.session.id } : {};
  }
  const editor = BslSessionEditor.create(el('bsl-polished-session'), {
    onEditing() {
      for (const id of ['recordStart','recordPause','recordStop']) el(id).disabled = busy || !envelope || editor.isOpen();
      renderUnknownAction();
    },
    async onSave(next, snapshot) {
      if ((state.editingSessionId || null) !== snapshot.context) return false;
      if (state.editingSessionId) { edited = next; render(); return true; }
      return change('edit', next, snapshot.revision);
    },
    async onDiscard(snapshot) { return change('discard', null, snapshot.revision); },
  });
  el('recordStart').addEventListener('click',()=>change('start'));
  el('recordPause').addEventListener('click',()=>change(paused(current())?'resume':'pause'));
  el('recordStop').addEventListener('click',()=>change('stop'));
  function confirmClear(action) {
    if (busy || !envelope?.session || state.editingSessionId || editor.isOpen()) return;
    clearAction = action;
    clearRevision = envelope.revision;
    renderUnknownAction();
    el('recordKeepTimes').focus();
  }
  el('recordUnknown').addEventListener('click', () => confirmClear('unknown'));
  el('recordCancel').addEventListener('click', () => confirmClear('cancel'));
  el('recordKeepTimes').addEventListener('click', () => {
    clearRevision = null;
    renderUnknownAction();
    el(clearAction === 'cancel' ? 'recordCancel' : 'recordUnknown').focus();
  });
  el('recordClearTimes').addEventListener('click', async () => {
    if (clearRevision == null || busy) return;
    const cancelling = clearAction === 'cancel';
    if (await change('discard', null, clearRevision)) {
      resetCaptureTimeFields();
      el('recordStart').focus();
      showToast(cancelling ? 'Session cancelled. Start again whenever you are ready.' : 'Session times cleared. You can save your catch.');
    }
  });
  // Only redraw visible, minute-level information; no background timer is needed.
  window.setInterval(()=>{if(!document.hidden && el('page-capture').classList.contains('is-active') && current() && !current().endedAt)render();},30000);
  document.addEventListener('visibilitychange',()=>{if(!document.hidden)load().catch(error=>showToast(error.message,true));});
  return { load, render, capture, saveFields, editHaul(record){editor.reset();edited=clone(record);original=clone(record);} };
}

async function initialize() {
  cacheElements();
  fishingActivity = createFishingActivity();
  restoreUiOpacity();
  bindUiOpacity();
  bindNavigation();
  bindProfiles();
  bindMethodSwitches();
  bindMap();
  bindMapFilters();
  bindCapture();
  bindJournal();
  bindSalesCalendar();
  bindStatsFilters();
  try {
    const [bootstrap, saleSpots, saleChannels] = await Promise.all([
      request("/api/bootstrap"),
      request("/sale-spots.json").catch(() => []),
      request("/api/sale-channels").catch(() => null),
    ]);
    state.saleOriginReference = Array.isArray(saleSpots) ? saleSpots : [];
    state.saleChannelSettings = saleChannels;
    normalizeBootstrap(bootstrap);
    setSourceState(bootstrap.source || bootstrap.provenance || {});
    populateOptions();
    renderRegions();
    applyMapFilters();
    await Promise.all([
      loadSessions().catch(() => []),
      fishingActivity.load(),
      loadFishingProfiles().catch(() => []),
      loadLegacyMigrationStatus().catch(() => null),
    ]);
    refreshProfileOptions();
    refreshEquipmentOptions();
    els.app.classList.remove("is-hidden");
    initializeDesktopScaling();
    if (!state.selectedZone) homeMap({ mainland: true });
    els.boot.remove();
    // Let the completed map paint before checking for fresh reference data.
    window.requestAnimationFrame(() => window.requestAnimationFrame(() => {
      request("/api/background-refresh", { method: "POST" }).catch(() => {});
      window.setTimeout(refreshLiveBootstrap, 1400);
    }));
  } catch (error) {
    els.boot.removeAttribute("aria-label");
    els.bootText.textContent = `Could not open the fishing data: ${error.message}`;
    els.bootText.style.color = "var(--fish-danger)";
  }
}

async function refreshLiveBootstrap(attempt = 0) {
  try {
    const fresh = await request("/api/bootstrap");
    const previousZone = state.selectedZone;
    const previousPoint = state.selectedPoint;
    const maskChanged = state.data?.fishingRegionLayer?.revision !== fresh.fishingRegionLayer?.revision;
    if (maskChanged) window.BslGamePins?.close();
    normalizeBootstrap(fresh);
    setSourceState(fresh.source || fresh.provenance || {});
    populateOptions();
    renderRegions();
    applyMapFilters();
    if (previousZone && state.selectedZone?.rgb === previousZone.rgb) {
      let updatedZone = state.zoneByRgb.get(previousZone.rgb);
      if (maskChanged && previousPoint && previousPoint.sourceKind !== "ranking") {
        const resolved = await request(`/api/zone-at?x=${Math.floor(previousPoint.x)}&y=${Math.floor(previousPoint.y)}`);
        updatedZone = state.zoneByRgb.get(normalizeRgb(resolved.rgb ?? resolved.zone?.rgb)) || resolved.zone;
      }
      if (!updatedZone && state.selectedZone?.rgb === previousZone.rgb) closeSpotDrawer();
      else if (updatedZone && state.selectedZone?.rgb === previousZone.rgb) {
        const tableChanged = JSON.stringify(previousZone.tableSource) !== JSON.stringify(updatedZone.tableSource)
          || JSON.stringify(previousZone.accuracyNotes) !== JSON.stringify(updatedZone.accuracyNotes);
        // Old ranking clusters no longer attest to the current boundary revision.
        const updatedPoint = maskChanged && previousPoint?.sourceKind === "ranking" ? null : previousPoint;
        selectZone(updatedZone, updatedPoint);
        if (tableChanged || maskChanged) await loadSpotDetails(updatedZone.rgb);
      }
    }
    // A full source-table sweep takes minutes, not the former five-second window.
    window.setTimeout(() => refreshLiveBootstrap(0), fresh.source?.refreshInProgress ? 5000 : 60000);
  } catch {
    window.setTimeout(() => refreshLiveBootstrap(attempt + 1), Math.min(60000, 5000 * (attempt + 1)));
  }
}

document.addEventListener("DOMContentLoaded", initialize);
