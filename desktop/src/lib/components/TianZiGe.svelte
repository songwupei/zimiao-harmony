<script lang="ts"></script>

<svg class="tzg" viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
  <rect x="1.2" y="1.2" width="97.6" height="97.6" rx="1.2" />
  <line class="dash" x1="50" y1="1.2" x2="50" y2="98.8" />
  <line class="dash" x1="1.2" y1="50" x2="98.8" y2="50" />
</svg>

<style>
  .tzg {
    width: 100%;
    height: 100%;
    display: block;
    color: var(--grid-line, var(--line));
    overflow: visible;
  }

  rect,
  line {
    fill: none;
    stroke: currentColor;
    vector-effect: non-scaling-stroke;
  }

  rect {
    stroke-width: 1;
    opacity: 0.9;
  }

  .dash {
    stroke-width: 1;
    stroke-dasharray: 3 4;
    opacity: 0.55;
  }
</style>
