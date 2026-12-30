# Design Guide

How MyMeta looks and how to keep new UI consistent. The source of truth is
`lib/theme/app_theme.dart` and `lib/widgets/app_card.dart`; this page is the
short version.

## Principles

1. **Plain language on screen, details in the log.** Messages say what happened
   and what to do next. Tool names, exit codes and stack traces go to
   `UserData\logs\mymeta.log`.
2. **Every failure leads to the log.** Use `SnackbarHelper.showFailure` — it
   shows a short message, the log location and an *Open log* button.
3. **Group by task, not by technology.** Settings are ordered by what people
   want to do: look up metadata → decide how files change → tools → help →
   appearance → updates.
4. **Fold away what's rarely needed.** Cards that are set once (API keys, tools
   when installed, appearance) are collapsible and show a one-line summary when
   folded.
5. **One accent colour.** All emphasis uses the user's accent colour; success,
   warning and danger colours are only for status.

## Building blocks

| Widget | Use for |
|--------|---------|
| `AppCard` | Every settings section. `collapsible`, `initiallyExpanded`, `status`, `summary` control folding. |
| `AppStatusChip` | "Ready" / "Setup needed" in a card header. |
| `AppSettingRow` | A setting: title, wrapping explanation, control on the right. |
| `AppLabeledInput` | A text field with title, explanation and optional link. |
| `AppCardDivider` | Separates groups inside a card. |
| `SnackbarHelper` | `showSuccess`, `showInfo`, `showWarning`, `showFailure` (with *Open log*). |
| `LogAccess` | Open the log, the log folder, or the GitHub issues page. |

Explanations are one or two short sentences, written for someone who has never
heard of FFmpeg: say what the option does and when you'd want it.

## Tokens

**Spacing** (`AppSpacing`): xs 8 · sm 12 · md 16 · lg 24 · xl 32 · xxl 48.
Cards use `lg` padding and `md` gaps between cards.

**Shape** (`AppDimensions`): cards 12 px radius, inputs 8 px, tab bar 48 px high.

**Type**: Roboto (bundled in `design/fonts`). Card titles use
`displaySmall` (20, semibold); setting titles `titleMedium` (16, semibold);
explanations `bodySmall` (12–13, secondary colour).

**Colours** (`AppColors`):

| Role | Light | Dark |
|------|-------|------|
| Background | `#F9FAFB` | `#111827` |
| Surface | `#FFFFFF` | `#1F2937` |
| Border | `#E5E7EB` | `#374151` |
| Text primary / secondary | `#111827` / `#6B7280` | `#F9FAFB` / `#9CA3AF` |
| Success · Warning · Danger | `#10B981` · `#F1C232` · `#EF4444` | same |

Accent colours (`AccentColorPicker`): Indigo (default), Blue, Purple, Pink, Red,
Orange, Green, Teal.

## Layout

- Custom title bar; the tab bar (Renamer · Formats · Settings) slides in when
  hovering the title bar — this is intentional.
- Pages reserve `AppDimensions.tabBarHeight` at the top.
- Renamer actions float bottom-right in three groups: search · *Rename / Cover /
  Info* switches + **Apply all** · undo / clear.
- Each file card shows source → new name, a metadata preview and, after Apply,
  a one-line result with a coloured icon (done, note, failed, skipped).

## Release notes

Short and sweet, in `CHANGELOG.md` and on GitHub:

- At most six bullets, one line each, the most useful change first.
- Say what's better for the user. No technical background, no intro text.
- Small fixes share one bullet: "Smaller fixes for covers and file names."
- A known issue only when it affects updating or starting MyMeta.

The app shows these bullets in the update message (`ReleaseHighlights`). It
shortens longer notes, but bullets written this way appear as they are.
