// Small progressive enhancements; every page works without JavaScript.
import "@hotwired/turbo-rails"

const LOCALES = { zh: "zh", "zh-tw": "zh-TW", "zh-hk": "zh-TW", "zh-hant": "zh-TW", ja: "ja", ko: "ko", es: "es", pt: "pt", de: "de", fr: "fr", ru: "ru", en: "en" }
const NAMES = { en: "English", zh: "简体中文", "zh-TW": "繁體中文", ja: "日本語", ko: "한국어", es: "Español", pt: "Português", de: "Deutsch", fr: "Français", ru: "Русский" }
const SWITCH = { en: "View this page in", zh: "切换到", "zh-TW": "切換到", ja: "表示言語を切り替え：", ko: "언어 변경:", es: "Ver esta página en", pt: "Ver esta página em", de: "Diese Seite anzeigen auf", fr: "Afficher cette page en", ru: "Открыть страницу на языке" }

function preferredLocale() {
  for (const tag of navigator.languages || [navigator.language || ""]) {
    const t = tag.toLowerCase()
    if (LOCALES[t]) return LOCALES[t]
    if (t.startsWith("zh-tw") || t.startsWith("zh-hk") || t.startsWith("zh-hant")) return "zh-TW"
    const base = t.split("-")[0]
    if (LOCALES[base]) return LOCALES[base]
  }
  return null
}

// Suggest (never force) the visitor's language: pages stay identical for everyone, so they stay cacheable.
function suggestLanguage() {
  const bar = document.getElementById("lang-suggest")
  if (!bar) return
  const current = document.body.dataset.locale
  const want = preferredLocale()
  let dismissed = false
  try { dismissed = localStorage.getItem("lang-dismissed") === "1" || localStorage.getItem("lang-chosen") } catch (e) {}
  if (!want || want === current || dismissed) return
  const hreflang = { "zh-TW": "zh-Hant", zh: "zh-Hans", pt: "pt-BR" }[want] || want
  const link = document.querySelector(`link[rel=alternate][hreflang="${hreflang}"]`)
  if (!link) return
  bar.innerHTML = `<div class="wrap"><span>${SWITCH[want]}</span> <a href="${link.href}" lang="${hreflang}">${NAMES[want]}</a><button type="button" aria-label="Close">×</button></div>`
  bar.hidden = false
  bar.querySelector("button").addEventListener("click", () => { bar.hidden = true; try { localStorage.setItem("lang-dismissed", "1") } catch (e) {} })
}

// Ads: every eligible ad is in the (cached) page; show one at random, weighted.
function showAds() {
  const shown = new Set()
  // The slot with fewer candidates picks first, so the other one can still show a different ad.
  ;[...document.querySelectorAll("[data-ads]")].sort((a, b) => a.querySelectorAll(".adx").length - b.querySelectorAll(".adx").length).forEach(slot => {
    const site = slot.dataset.ads === "site"
    try { if (site && sessionStorage.getItem("ad-closed")) return slot.remove() } catch (e) {}
    const all = [...slot.querySelectorAll(".adx")]
    const fresh = all.filter(a => !shown.has(a.dataset.id)) // avoid the same ad twice on one page
    const ads = fresh.length ? fresh : all
    let r = Math.random() * ads.reduce((n, a) => n + (+a.dataset.w || 1), 0)
    const pick = ads.find(a => (r -= (+a.dataset.w || 1)) < 0) || ads[0]
    shown.add(pick.dataset.id)
    all.forEach(a => a !== pick && a.remove())
    pick.hidden = false
    slot.hidden = false
    if (site) document.body.classList.add("has-ad")
    slot.querySelector("[data-ad-close]")?.addEventListener("click", () => {
      try { sessionStorage.setItem("ad-closed", "1") } catch (e) {}
      document.body.classList.remove("has-ad")
      slot.remove()
    })
  })
}

function wire() {
  showAds()
  suggestLanguage()
  document.querySelectorAll(".lang a").forEach(a => a.addEventListener("click", () => { try { localStorage.setItem("lang-chosen", "1") } catch (e) {} }))
  const toggle = document.querySelector("[data-theme-toggle]")
  toggle?.addEventListener("click", () => {
    const next = document.documentElement.dataset.theme === "light" ? "dark" : "light"
    document.documentElement.dataset.theme = next
    try { localStorage.setItem("theme", next) } catch (e) {}
  })
  document.querySelectorAll("form[data-autosubmit] select").forEach(s => s.addEventListener("change", () => s.form.requestSubmit()))
  reveal()
}

// Fade cards and panels in as they scroll into view, staggered within each grid.
let observer
function reveal() {
  observer?.disconnect()
  if (!("IntersectionObserver" in window) || matchMedia("(prefers-reduced-motion: reduce)").matches) return
  observer = new IntersectionObserver(entries => {
    for (const e of entries) {
      if (!e.isIntersecting) continue
      const el = e.target
      el.classList.add("in")
      observer.unobserve(el)
      setTimeout(() => el.classList.add("done"), 700 + (parseInt(el.style.getPropertyValue("--d")) || 0))
    }
  }, { rootMargin: "0px 0px -6% 0px" })
  const fold = window.innerHeight
  document.querySelectorAll("main .card, main .cat, main .stat, main .box, main .row, main .faq").forEach(el => {
    if (el.getBoundingClientRect().top < fold) return // already visible: show at once
    const siblings = [...el.parentElement.children]
    el.style.setProperty("--d", `${Math.min(siblings.indexOf(el), 8) * 45}ms`)
    el.classList.add("rv")
    observer.observe(el)
  })
}

// Spotlight that follows the pointer on cards (desktop only).
document.addEventListener("pointermove", e => {
  if (e.pointerType !== "mouse") return
  const el = e.target.closest?.(".card, .cat")
  if (!el) return
  const r = el.getBoundingClientRect()
  el.style.setProperty("--mx", `${e.clientX - r.left}px`)
  el.style.setProperty("--my", `${e.clientY - r.top}px`)
}, { passive: true })

// Close the language and "more" menus when clicking elsewhere or pressing Escape. Registered once.
document.addEventListener("click", e => document.querySelectorAll("details.lang[open], details.navmore[open]").forEach(d => { if (!d.contains(e.target)) d.open = false }))
document.addEventListener("keydown", e => { if (e.key === "Escape") document.querySelectorAll("details.lang[open], details.navmore[open]").forEach(d => { d.open = false }) })

document.addEventListener("turbo:load", wire)
