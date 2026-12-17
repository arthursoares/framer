'use strict';

// Framer site — progressive enhancement only. Every page works without this file.

const statusRegion = document.querySelector('#site-status');
const announce = (message) => {
  if (!statusRegion) return;
  statusRegion.textContent = '';
  window.requestAnimationFrame(() => { statusRegion.textContent = message; });
};
const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');

/* ---------- Before/after comparison ---------- */
const comparison = document.querySelector('#comparison');
const range = document.querySelector('#comparison-range');
const valueOutput = document.querySelector('#comparison-value');

const setSplit = (percent) => {
  const value = Math.round(Math.min(100, Math.max(0, percent)));
  comparison.style.setProperty('--split', `${value}%`);
  comparison.dataset.edge = value <= 4 ? 'start' : value >= 96 ? 'end' : '';
  range.value = String(value);
  valueOutput.textContent = `${value}%`;
  range.setAttribute('aria-valuetext', `${value}% of the Framer finish revealed`);
};

if (comparison && range && valueOutput) {
  document.querySelector('.comparison-controls').hidden = false;
  comparison.classList.add('is-interactive');
  range.addEventListener('input', () => setSplit(Number(range.value)));
  setSplit(Number(range.value));

  // Drag directly on the photo. touch-action: pan-y keeps vertical page scrolling.
  let activePointer = null;
  const splitFromPointer = (event) => {
    const box = comparison.getBoundingClientRect();
    if (box.width > 0) setSplit(((event.clientX - box.left) / box.width) * 100);
  };
  comparison.addEventListener('pointerdown', (event) => {
    if (event.button !== 0) return;
    activePointer = event.pointerId;
    comparison.setPointerCapture(event.pointerId);
    comparison.classList.add('is-dragging');
    splitFromPointer(event);
  });
  comparison.addEventListener('pointermove', (event) => {
    if (event.pointerId === activePointer) splitFromPointer(event);
  });
  const endDrag = (event) => {
    if (event.pointerId !== activePointer) return;
    activePointer = null;
    comparison.classList.remove('is-dragging');
  };
  comparison.addEventListener('pointerup', endDrag);
  comparison.addEventListener('pointercancel', endDrag);
  comparison.addEventListener('lostpointercapture', endDrag);
}

/* ---------- Look selector ---------- */
const viewer = document.querySelector('[data-viewer]');
const detailPanel = viewer && viewer.querySelector('[data-look-detail]');

if (viewer && comparison && range && detailPanel) {
  const beforeImage = comparison.querySelector('.comparison-before');
  const finishImage = comparison.querySelector('.comparison-finish');
  const items = [...viewer.querySelectorAll('.look-item')];
  let swapToken = 0;

  const renderDetail = (item) => {
    const pick = item.querySelector('.look-pick');
    const eyebrow = pick.querySelector('.eyebrow').textContent;
    const title = pick.querySelector('.look-title').textContent;
    const body = item.querySelector('.look-body').cloneNode(true);
    const heading = document.createElement('h3');
    heading.textContent = title;
    const label = document.createElement('p');
    label.className = 'eyebrow';
    label.textContent = eyebrow;
    detailPanel.replaceChildren(label, heading, ...body.childNodes);
    detailPanel.hidden = false;
    return title;
  };

  const loadImage = (img, src, alt, width, height) => new Promise((resolve) => {
    img.alt = alt;
    img.width = width;
    img.height = height;
    if (img.getAttribute('src') === src) { resolve(); return; }
    const done = () => resolve();
    img.addEventListener('load', done, { once: true });
    img.addEventListener('error', done, { once: true });
    img.loading = 'eager';
    img.src = src;
  });

  const select = async (item, { focus = false, quiet = false } = {}) => {
    const button = item.querySelector('.look-pick');
    for (const other of items) {
      const active = other === item;
      other.classList.toggle('is-active', active);
      other.querySelector('.look-pick').setAttribute('aria-pressed', String(active));
    }
    const title = renderDetail(item);
    if (focus) button.focus();

    const token = ++swapToken;
    const { before, beforeAlt, after, afterAlt } = item.dataset;
    const width = Number(item.dataset.width);
    const height = Number(item.dataset.height);
    const animate = !reduceMotion.matches && finishImage.getAttribute('src') !== after;
    if (animate) comparison.classList.add('is-swapping');
    await Promise.all([
      loadImage(beforeImage, before, beforeAlt, width, height),
      loadImage(finishImage, after, afterAlt, width, height),
    ]);
    if (token !== swapToken) return;
    comparison.classList.remove('is-swapping');
    if (!quiet) announce(`Comparing ${title} with the original.`);
  };

  // Replace each no-JS link with a toggle button that keeps the same content.
  for (const item of items) {
    const link = item.querySelector('.look-pick');
    const button = document.createElement('button');
    button.type = 'button';
    button.className = link.className;
    button.setAttribute('aria-pressed', 'false');
    button.setAttribute('aria-controls', 'comparison');
    button.append(...link.childNodes);
    link.replaceWith(button);
    button.addEventListener('click', () => select(item));
  }

  // Arrow keys move between looks while focus is inside the list.
  viewer.querySelector('.look-list').addEventListener('keydown', (event) => {
    const keys = ['ArrowDown', 'ArrowRight', 'ArrowUp', 'ArrowLeft'];
    if (!keys.includes(event.key)) return;
    const index = items.findIndex((item) => item.contains(document.activeElement));
    if (index < 0) return;
    event.preventDefault();
    const step = event.key === 'ArrowDown' || event.key === 'ArrowRight' ? 1 : -1;
    const next = items[(index + step + items.length) % items.length];
    next.querySelector('.look-pick').focus();
    next.querySelector('.look-pick').scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: reduceMotion.matches ? 'auto' : 'smooth' });
  });

  viewer.classList.add('is-enhanced');
  select(items.find((item) => item.classList.contains('is-active')) || items[0], { quiet: true });
}

/* ---------- Copy buttons ---------- */
for (const button of document.querySelectorAll('[data-copy]')) {
  const code = document.getElementById(button.dataset.copy);
  if (!code) continue;
  button.hidden = false;
  button.setAttribute('aria-label', 'Copy command');
  let resetTimer = 0;
  button.addEventListener('click', async () => {
    window.clearTimeout(resetTimer);
    try {
      await navigator.clipboard.writeText(code.textContent);
      button.textContent = 'Copied';
      button.classList.add('is-copied');
      announce('Command copied to clipboard.');
    } catch {
      const selection = window.getSelection();
      const selected = document.createRange();
      selected.selectNodeContents(code);
      selection.removeAllRanges();
      selection.addRange(selected);
      button.textContent = 'Selected';
      announce('Copying is unavailable here. The command is selected; use your keyboard copy shortcut.');
    }
    resetTimer = window.setTimeout(() => {
      button.textContent = 'Copy';
      button.classList.remove('is-copied');
    }, 2000);
  });
}

// Keep horizontally scrolling code blocks reachable by keyboard.
for (const pre of document.querySelectorAll('pre')) {
  if (pre.scrollWidth > pre.clientWidth || pre.closest('.code-block')) pre.tabIndex = 0;
}
