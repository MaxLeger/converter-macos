# Converter Patch Documentation Design

## Purpose

Document what the completed lecture-analysis patch changes and why it matters. The package must work both as public GitHub documentation and as a precise handoff to another coding agent.

The central story is not that Converter invented transcript-to-slide alignment. The patch turns established primitives into a focused local interchange layer for the LLM era:

> A video link locates a lecture. Converter translates the downloaded lecture into a compact, auditable multimodal document that another program can understand consistently.

## Audiences

The documentation serves four readers:

1. a nontechnical visitor deciding what Converter is;
2. a user installing and running the macOS app;
3. a developer maintaining the Swift implementation; and
4. an AI coding agent receiving the project without this conversation.

## Documentation Set

The patch adds or updates these public files:

- `README.md`: short product overview, workflow, quick start, output preview, and links to deeper documentation;
- `docs/PRODUCT-THESIS.md`: the patch narrative, the problem with link-only comprehension, prior-art context, and the distinctive product framing;
- `docs/ARCHITECTURE.md`: the two-layer product architecture, analysis stages, component ownership, data flow, progress, cancellation, and failure rules;
- `docs/EXPORT-FORMAT.md`: the canonical three-artifact output contract, field definitions, invariants, and a compact example;
- `docs/OPERATIONS.md`: requirements, setup, permissions, build, tests, release packaging, troubleshooting, privacy, and legal-use notes;
- `CLAUDE-HANDOFF.md`: an agent-oriented summary of current behavior, important decisions, verified state, known environmental limitations, and safe GitHub publishing steps.

The existing implementation specifications and plans remain as historical engineering records.

## Voice and Framing

The voice should be warm, compact, and credible. A small amount of charm is welcome, especially in the patch summary, but technical contracts must remain literal.

Preferred language:

- “Converter helps a lecture hold still long enough to understand it.”
- “The link is the locator; Converter is the translation layer.”
- “The export is evidence, not an AI-generated interpretation.”

Avoid claims that the category, algorithm, schema, or product is unprecedented. Prior-art discussion must say that slide/transcript alignment is established, while the minimal, portable, auditable LLM handoff is the product thesis. Research and commercial examples must be linked to verifiable sources.

## Canonical Patch Thesis

The documentation will express the thesis in this compact form:

```text
lecture video
→ ordered visual states
+ timestamped transcript
+ explicit alignment
+ optional OCR
→ portable LLM-readable multimodal document
```

The transcript carries most teaching and reasoning. Representative images resolve visual references such as “here,” “this level,” or “the orange section.” OCR improves search and indexing but remains optional metadata. The image and aligned speech are authoritative.

## Technical Truth Requirements

Every document must match the implementation:

- downloading and MP3/MP4 conversion remain the first independent layer;
- analysis is an explicit, secondary process that reuses a local media file;
- analysis is local and uses FFmpeg, Apple Speech, AVFoundation, and Vision;
- sparse one-frame-per-second sampling feeds perceptual-hash, luminance-histogram, and block-luma comparisons;
- stable changes require debounce and a minimum interval;
- the pipeline is validate → prepare audio → transcribe → detect slides → OCR → align → export;
- the export contains exactly `transcript.json`, `aligned.json`, and referenced images under `slides/`;
- each transcript segment appears exactly once in `aligned.json`;
- OCR failure is nonfatal, while cancellation and missing authoritative images remain fatal;
- export is staged and atomically published without overwriting an existing result;
- no summaries, notes, original video, SRT/TXT, manifest, `slides.json`, or `analysis.json` are exported;
- local analysis requires macOS 26 or newer, while downloading supports macOS 13 or newer.

## Verification and Handoff

Documentation must record the latest verified state without overstating sandbox coverage:

- 40 Swift tests pass with 0 failures;
- 3 AVFoundation/Vision tests skip only in Codex's restricted runtime;
- the deterministic sample produces four stable visual intervals;
- the Release app builds as a universal `arm64` and `x86_64` binary;
- the ZIP archive validates successfully;
- the completed implementation is on `main` at commit `ffc4cd0` when this documentation effort begins.

The handoff will explain that the GitHub repository has not yet been created from this workspace because direct GitHub authentication/network access was unavailable. It will give Claude non-destructive commands to create a public repository, add `origin`, and push `main`, with checks that prevent overwriting an existing remote.

## Acceptance Criteria

- A new reader can explain Converter's purpose after reading the opening screenful of `README.md`.
- The product thesis distinguishes prior art from the patch's product positioning.
- The export format is sufficient for an independent consumer to parse without reading Swift source.
- Architecture and operations claims resolve to live files, types, commands, or tested behavior.
- The Claude handoff contains no conversational dependency, secrets, placeholders, or ambiguous next action.
- All Markdown links and referenced repository paths resolve.
- The documentation introduces no promise of summaries or outputs that the app intentionally removed.
