<script lang="ts">
  import { fontFamilyFor } from "../fonts";

  let {
    ch,
    cp,
    size = 30,
  }: {
    ch: string;
    cp: number;
    size?: number;
  } = $props();
</script>

<span
  class="glyph"
  style={`font-family: ${fontFamilyFor(cp)}; font-size: ${size}px; line-height: 1;`}
>{ch}</span
>

<style>
  .glyph {
    display: inline-block;
    white-space: nowrap;
    user-select: text;
  }
</style>
