# Product thesis

Converter helps a lecture hold still long enough to understand it.

## The problem with a link

A lecture link is a locator. It tells a program where a recording lives; it does
not tell it what happened in the room.

Hand a language model a video URL and one of a few things occurs. It fetches a
description and a title. It finds an auto-generated caption track, if one
exists, and reasons over a wall of undifferentiated text. Or it declines, because
it cannot watch anything. In every case the same information is lost: **what was
on screen while each sentence was spoken.**

That loss matters more than it first appears, because teaching is full of
references that only resolve visually.

> "As you can see *here*, *this level* feeds the one below it, and *the orange
> section* is where it breaks down."

Every italicised phrase is unrecoverable from the transcript alone. A caption
track preserves the words and discards their referent. The lecture becomes
readable and stops being understandable.

## What the patch changes

Converter already downloaded permitted media. The patch adds a second, optional,
manually started layer that translates a downloaded lecture into a compact
multimodal document another program can read consistently.

```text
lecture video
→ ordered visual states
+ timestamped transcript
+ explicit alignment
+ optional OCR
→ portable LLM-readable multimodal document
```

The link is the locator; Converter is the translation layer.

Three files come out: `transcript.json`, `aligned.json`, and the images under
`slides/` that `aligned.json` references. A consumer that can read JSON and open
a JPEG has everything. No database, no server, no account, no proprietary
container. See [EXPORT-FORMAT.md](EXPORT-FORMAT.md).

## What each part is for

**The transcript carries most of the teaching.** Reasoning, argument, emphasis,
digression — nearly all of it is spoken. This is the bulk of the signal.

**The images resolve the references the transcript cannot.** They exist to
answer "here", "this level", "the orange section". Converter exports one
representative image per stable visual state, not one per second, because a
model needs the state that was on screen, not a flipbook of it.

**OCR is optional metadata.** It makes the package searchable and indexable. It
is allowed to be empty and allowed to be wrong; a failed OCR pass never fails a
run. When OCR and the picture disagree, the image and the aligned speech are
authoritative.

That ordering is the whole design. It is why OCR failure is nonfatal while a
missing image is fatal.

## The export is evidence, not an interpretation

An earlier version of this app generated summaries and structured notes. They
were removed deliberately (commit `7ed709b`).

The reason is that a summary is a lossy, unauditable interpretation produced
before anyone knows what question will be asked of it. Once a summary exists, it
tends to be the thing that gets read, and the recording behind it stops being
consulted. Worse, a summary produced by one model and consumed by another
launders a guess into an apparent fact, with no way to check it.

What Converter exports instead is closer to a court record than a book report:
timestamps, speech as recognized, the images that were actually on screen, and
an explicit statement of which speech goes with which image. Every claim a
downstream model makes from this package can be traced back to a timestamp and a
picture.

The export is evidence, not an AI-generated interpretation. Interpretation is
the consumer's job, and it should happen with the question already in hand.

## Prior art

**Aligning slides with transcripts is established work, and this patch does not
invent it.** Saying otherwise would be false.

Lecture-capture platforms have detected slide changes, run OCR over them, and
built searchable indexes for well over a decade. [Panopto](https://www.panopto.com/),
[Echo360](https://echo360.com/), and [Kaltura](https://www.kaltura.com/) all
ship slide detection and in-video text search as standard features.
[VideoLectures.NET](https://videolectures.net/) has published slide-synchronized
academic talks since the 2000s. There is a substantial academic literature on
lecture-video segmentation, slide-boundary detection, and speech-to-slide
alignment; the techniques Converter uses — perceptual hashing, luminance
histogram comparison, block-level luma difference, temporal debouncing — are all
well-known primitives rather than novel contributions.

The individual pieces here are, without exception, ordinary.

## The actual product claim

The claim is not the category, the algorithm, or the schema. It is the shape of
the output and who it is for.

Existing systems align slides and speech **in order to serve a human a searchable
web player**. The alignment lives inside a platform, behind an account, as a
feature of a viewer. It is a destination.

Converter aligns slides and speech **in order to hand another program a file**.
The output is:

- **minimal** — three artifacts, no manifest, no container, nothing to negotiate;
- **portable** — plain JSON and JPEG on local disk, readable by anything;
- **auditable** — every assertion traces to a timestamp and an image, with the
  invariant that each transcript segment appears exactly once;
- **local** — the media, the transcription, the OCR, and the export never leave
  the machine;
- **an interchange format, not a destination** — Converter has no viewer, and
  deliberately does not want one.

That is a product-positioning claim about the LLM era, not a research claim. The
useful question stopped being "can a system align slides to speech" — it can,
and has for years — and became "what is the smallest honest file you can hand a
model so it understands a lecture the way someone in the room did."

Converter is an answer to the second question.

## Non-goals

- Summarizing, note-taking, or study-guide generation.
- A viewer, player, or web interface.
- Cloud processing, accounts, or telemetry.
- Circumventing access controls. Converter downloads what a user is permitted to
  download; see the legal note in [OPERATIONS.md](OPERATIONS.md).
- Being a lecture-capture platform. It is a translation step that ends in a
  folder.
