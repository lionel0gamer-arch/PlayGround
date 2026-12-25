#!/usr/bin/env bash
set -euo pipefail
run() { /usr/bin/time -p "$@"; }
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL.}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR for screenshot evidence.}"
[[ "$CAPTURE_URL" == http://* || "$CAPTURE_URL" == https://* ]] || { echo 'CAPTURE_URL must be an http(s) URL.' >&2; exit 1; }
if ! command -v playwright-cli >/dev/null 2>&1; then echo 'playwright-cli browser infrastructure is unavailable.' >&2; exit 75; fi
run mkdir -p "$CAPTURE_DIR"
SESSION="omg-capture-$$"
OPEN=false
cleanup() {
  if [[ "$OPEN" == true ]]; then
    /usr/bin/time -p playwright-cli -s="$SESSION" close >/dev/null 2>&1 || true
    OPEN=false
  fi
}
trap cleanup EXIT INT TERM
if run playwright-cli -s="$SESSION" open "$CAPTURE_URL"; then OPEN=true; else echo 'Browser could not open the preview URL.' >&2; exit 75; fi
# Let client-side rendering and web fonts settle before checking the actual page.
if ! run playwright-cli -s="$SESSION" eval '() => new Promise(resolve => setTimeout(resolve, 1400))' >/dev/null; then echo 'Browser failed while waiting for rendered content.' >&2; exit 75; fi
if ! run playwright-cli -s="$SESSION" eval '() => { const root=document.querySelector("main")||document.body; const text=(root.innerText||"").trim(); const rect=root.getBoundingClientRect(); return JSON.stringify({title:document.title,textLength:text.length,width:rect.width,height:rect.height,ready:document.readyState}); }' >"$CAPTURE_DIR/.render-check"; then echo 'Unable to inspect the rendered page.' >&2; exit 75; fi
if ! run node -e 'const fs=require("node:fs");const lines=fs.readFileSync(process.argv[1],"utf8").split(/\r?\n/);let r;for(const line of lines){try{const x=JSON.parse(line);if(typeof x==="string"&&x.startsWith("{"))r=JSON.parse(x)}catch{}}if(!r||r.textLength<1||r.width<1||r.height<1){console.error("Page loaded but rendered content is empty or has no layout.");process.exit(1)}' "$CAPTURE_DIR/.render-check"; then cat "$CAPTURE_DIR/.render-check" >&2; exit 1; fi
if ! run playwright-cli -s="$SESSION" resize 1280 900; then echo 'Browser failed while setting the desktop viewport.' >&2; exit 75; fi
if ! run playwright-cli -s="$SESSION" eval '() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))' >/dev/null; then echo 'Browser failed while settling the desktop view.' >&2; exit 75; fi
if ! run playwright-cli -s="$SESSION" screenshot --filename="$CAPTURE_DIR/final-desktop.png"; then echo 'Browser failed while capturing the desktop view.' >&2; exit 75; fi
if ! run playwright-cli -s="$SESSION" resize 390 844; then echo 'Browser failed while setting the mobile viewport.' >&2; exit 75; fi
if ! run playwright-cli -s="$SESSION" eval '() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))' >/dev/null; then echo 'Browser failed while settling the mobile view.' >&2; exit 75; fi
if ! run playwright-cli -s="$SESSION" screenshot --filename="$CAPTURE_DIR/final-mobile.png"; then echo 'Browser failed while capturing the mobile view.' >&2; exit 75; fi
if ! run playwright-cli -s="$SESSION" close; then echo 'Browser failed while closing the capture session.' >&2; exit 75; fi
OPEN=false
[[ -s "$CAPTURE_DIR/final-desktop.png" && -s "$CAPTURE_DIR/final-mobile.png" ]] || { echo 'Screenshot output is missing or empty.' >&2; exit 1; }
echo "Captured desktop and mobile previews from $CAPTURE_URL into $CAPTURE_DIR"
