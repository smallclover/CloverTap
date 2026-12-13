(() => {
  const stage = document.getElementById('stage');
  const fallback = document.getElementById('fallback');
  const id = new URLSearchParams(location.search).get('card');
  const card = Object.prototype.hasOwnProperty.call(specials, id) && specials[id];
  if (!card) return;

  let renderer;
  let drag;
  fallback.src = card.thumb;
  const clamp = value => Math.max(-1, Math.min(1, value));

  function release() {
    drag = null;
    fallback.classList.remove('tilting');
    fallback.style.transform = '';
  }

  function stopRenderer() {
    const previous = renderer;
    renderer = null;
    previous?.destroy();
  }

  function startRenderer() {
    if (renderer || document.hidden) return;
    try {
      renderer = window.HoloPack.sarWebGL.mount(stage, card);
    } catch {
      renderer = null;
    }
    stage.classList.toggle('static', !renderer);
    if (renderer) {
      stage.querySelector('canvas').addEventListener('webglcontextlost', () => {
        if (!renderer) return;
        stopRenderer();
        stage.classList.add('static');
      }, { once:true });
    }
  }

  stage.addEventListener('pointerdown', event => {
    if (renderer || !event.isPrimary || event.button !== 0) return;
    drag = { x:event.clientX, y:event.clientY, id:event.pointerId };
    fallback.classList.add('tilting');
    stage.setPointerCapture(event.pointerId);
  });
  stage.addEventListener('pointermove', event => {
    if (drag?.id !== event.pointerId) return;
    const yaw = clamp((event.clientX - drag.x) / 95) * 18;
    const pitch = clamp((event.clientY - drag.y) / 100) * -12;
    fallback.style.transform = `rotateY(${yaw}deg) rotateX(${pitch}deg)`;
  });
  stage.addEventListener('lostpointercapture', release);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) stopRenderer();
    else startRenderer();
  });
  window.addEventListener('pagehide', stopRenderer);
  window.addEventListener('pageshow', startRenderer);
  startRenderer();
})();
