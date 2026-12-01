// Draws a dynamic XFA form with the bundled pdf.js, one box per page, so the app can print it as
// an ordinary PDF. Runs in a hidden WebView2 window on Windows and an off-screen WKWebView on
// macOS; nothing is fetched from the network.
//
// Query: token=<job> (Windows, bytes come from the `xfa_source` command) or src=<url> (macOS);
// unit=pt (printing: 1 form unit = 1 pt) or px (macOS captures CSS pixels as points).
// Result: location.hash becomes #ready=<pages>:<width>x<height>:<fields whose text did not fit>
// or #error=<code>.
import * as pdfjs from './vendor/pdfjs/pdf.min.mjs';

pdfjs.GlobalWorkerOptions.workerSrc = './vendor/pdfjs/pdf.worker.min.mjs';
const asset = (path) => new URL(`./vendor/pdfjs/${path}`, document.baseURI).href;
const query = new URLSearchParams(location.search);

function report(state, detail) {
  window.__xfa = { state, detail };
  location.hash = `${state}=${detail}`;
  window.webkit?.messageHandlers?.belge?.postMessage({ state, detail: String(detail), pages: window.__xfaPages || [] });
}

async function source() {
  const token = query.get('token');
  if (token && window.__TAURI__) return new Uint8Array(await window.__TAURI__.core.invoke('xfa_source', { token }));
  const response = await fetch(query.get('src') || 'source.pdf');
  if (!response.ok) throw new Error('source');
  return new Uint8Array(await response.arrayBuffer());
}

// Links in the form are not followed; pdf.js only needs somewhere to put their attributes.
const linkService = {
  addLinkAttributes(link, url) { link.href = url; link.rel = 'noopener noreferrer nofollow'; },
  getDestinationHash: () => '#',
  getAnchorUrl: () => '#',
};

/**
 * "Sayfa 3 / 12" in a header or footer is text with the page fields embedded in it; pdf.js leaves
 * those two fields blank. They are filled here: a paragraph near the top or bottom edge, present
 * on most pages under the same name, with empty spans around a "/" or after "Sayfa"/"Page".
 */
function fillPageNumbers(sheets) {
  const blank = (node) => node.nodeType === 1 && node.tagName === 'SPAN' && !node.children.length && !node.textContent.trim();
  const candidates = sheets.map((sheet) => {
    const box = sheet.getBoundingClientRect();
    return [...sheet.querySelectorAll('.xfaRich p')].filter((p) => {
      const r = p.getBoundingClientRect();
      const edge = r.bottom - box.top < box.height * 0.14 || r.top - box.top > box.height * 0.86;
      const spans = [...p.childNodes].filter(blank);
      const text = p.textContent.trim();
      const pattern = (spans.length === 2 && /[\/|]|\bof\b/i.test(text)) || (spans.length === 1 && /^(sayfa|page|sf\.?|s\.)\s*:?$/i.test(text));
      return edge && pattern && text.length < 40;
    });
  });
  const names = new Map();
  for (const list of candidates) {
    for (const name of new Set(list.map((p) => p.closest('[xfaname]')?.getAttribute('xfaname') || ''))) names.set(name, (names.get(name) || 0) + 1);
  }
  candidates.forEach((list, index) => {
    for (const p of list) {
      const name = p.closest('[xfaname]')?.getAttribute('xfaname') || '';
      if (sheets.length > 1 && names.get(name) * 2 < sheets.length) continue;
      const spans = [...p.childNodes].filter(blank);
      spans[0].textContent = ` ${index + 1}`;
      if (spans[1]) spans[1].textContent = ` ${sheets.length}`;
      // The box was sized for the numbers; the substitute font must not wrap them.
      p.style.whiteSpace = 'nowrap';
    }
  });
}

/**
 * Replaces form controls with plain text boxes that look the same, so the PDF holds ordinary
 * selectable text and no control chrome. Text that does not fit its box (the substitute font can
 * be a little wider than the form's own) is shrunk until it does. Returns how many still overflow.
 */
function flatten(root) {
  let overflowing = 0;
  for (const control of [...root.querySelectorAll('textarea, select, input')]) {
    const type = (control.getAttribute('type') || 'text').toLowerCase();
    if (control.tagName === 'INPUT' && ['checkbox', 'radio', 'button', 'submit', 'image', 'hidden'].includes(type)) continue;
    const multiline = control.tagName === 'TEXTAREA';
    const value = control.tagName === 'SELECT'
      ? [...control.selectedOptions].map((o) => o.textContent).join(', ')
      : type === 'password' ? '•'.repeat(control.value.length) : control.value;
    const computed = getComputedStyle(control);
    const box = document.createElement('div');
    box.className = control.className;
    box.style.cssText = control.style.cssText;
    for (const key of ['fontFamily', 'fontSize', 'fontWeight', 'fontStyle', 'color', 'textAlign', 'letterSpacing', 'textIndent', 'paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft']) {
      box.style[key] = computed[key];
    }
    const size = parseFloat(computed.fontSize) || 10;
    const leading = parseFloat(computed.lineHeight) / size || 1.2;
    Object.assign(box.style, {
      boxSizing: 'border-box', overflow: 'hidden', lineHeight: String(leading), minWidth: '0', minHeight: '0',
      whiteSpace: multiline ? 'pre-wrap' : 'pre', overflowWrap: multiline ? 'anywhere' : 'normal',
      width: `${control.offsetWidth}px`, height: `${control.offsetHeight}px`, flex: '0 0 auto',
    });
    if (!multiline) Object.assign(box.style, { display: 'flex', alignItems: 'center', justifyContent: { center: 'center', right: 'flex-end', end: 'flex-end' }[computed.textAlign] || 'flex-start' });
    box.textContent = value;
    control.replaceWith(box);
    const fits = () => box.scrollHeight <= box.clientHeight + 1 && box.scrollWidth <= box.clientWidth + 1;
    for (let factor = 0.98; !fits() && factor >= 0.7; factor -= 0.02) box.style.fontSize = `${size * factor}px`;
    if (!fits()) overflowing += 1;
  }
  return overflowing;
}

async function main() {
  let doc;
  try {
    doc = await pdfjs.getDocument({
      data: await source(),
      enableXfa: true,
      isEvalSupported: false,
      enableScripting: false,
      cMapUrl: asset('cmaps/'),
      cMapPacked: true,
      standardFontDataUrl: asset('standard_fonts/'),
      wasmUrl: asset('wasm/'),
      iccUrl: asset('iccs/'),
    }).promise;
  } catch (error) {
    return report('error', error?.name === 'PasswordException' ? 'locked' : 'open');
  }
  const form = doc.allXfaHtml;
  if (!form?.children?.length) return report('error', 'not-xfa');

  // pt: CSS print units, the layer is enlarged by 96/72. px: one CSS pixel per point.
  const points = query.get('unit') !== 'px';
  const scale = points ? pdfjs.PixelsPerInch.PDF_TO_CSS_UNITS : 1;
  const unit = points ? 'pt' : 'px';
  const container = document.getElementById('pages');
  const sizes = [];
  for (const page of form.children) {
    const width = parseFloat(page.attributes.style.width);
    const height = parseFloat(page.attributes.style.height);
    const sheet = document.createElement('div');
    sheet.className = 'sheet';
    sheet.style.width = `${width}${unit}`;
    // Printing: a hair under the page height, so rounding never spills onto an empty extra page.
    sheet.style.height = `${points ? height - 0.6 : height}${unit}`;
    const layer = document.createElement('div');
    sheet.append(layer);
    container.append(sheet);
    pdfjs.XfaLayer.render({
      viewport: { transform: [scale, 0, 0, scale, 0, 0], scale, rotation: 0 },
      div: layer,
      xfaHtml: page,
      annotationStorage: doc.annotationStorage,
      linkService,
      intent: 'print',
    });
    sizes.push([width, height]);
  }
  const [w, h] = sizes[0];
  const style = document.createElement('style');
  style.textContent = `@page { size: ${w}pt ${h}pt; margin: 0 }`;
  document.head.append(style);

  // Fonts and pictures must be in place before text is measured and the page is captured.
  const settle = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  await Promise.race([document.fonts.ready, settle(8000)]);
  await Promise.race([Promise.all([...document.images].map((img) => (img.complete ? null : img.decode().catch(() => null)))), settle(8000)]);
  await settle(100);
  fillPageNumbers([...container.children]);
  const overflowing = flatten(container);
  await settle(50);
  window.__xfaPages = sizes;
  report('ready', `${sizes.length}:${w}x${h}:${overflowing}`);
}

main().catch(() => report('error', 'render'));
