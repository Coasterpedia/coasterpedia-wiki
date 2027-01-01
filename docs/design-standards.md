# Design standards

How Coasterpedia's modules, gadgets and templates should look, move and read. Follow this for anything a reader sees. If a rule doesn't fit what you're building, say so in your pull request and we'll work it out there.

The site runs on the [Citizen](https://www.mediawiki.org/wiki/Skin:Citizen) skin. Use its tokens for colour, spacing, type and motion, such as `--color-surface-1` and `--space-md`. Don't write your own values for something Citizen already provides, and don't add fallbacks like `var( --color-base, #222 )`, because they hide a token that isn't working.

## Shared classes

These are in the first part of `pages/mediawiki/Common.css` and load on every page. Use them as they are. If one needs adjusting in your component, limit the change to that component, as in `.ab-results .t-chip`.

| Class | Use it for |
| --- | --- |
| `t-chip` | One value in a row that people scan. Always neutral, and never clickable. Not for infoboxes, where the field's label already says what it is. |
| `t-status` | Whether an attraction is open, in between or gone: `--live`, `--transit` or `--ended`. |
| `t-facet` | A filter that can be on or off, with its count. |
| `t-segmented` | Picking exactly one of a few options. `--on-image` is for use over a photo or map. |
| `t-badge` | One fact with an icon. |
| `t-visually-hidden` | Words only a screen reader needs. |
| `t-icon--mask` | An icon file drawn in the colour of the text around it. |
| `t-photo-placeholder` | The space where a photo would go. |

## Shape

Use fully rounded corners for anything that shows a state or a choice, such as a status, a filter or a segmented control. Use 4px corners for facts and objects, such as badges, chips, thumbnails and buttons.

## Colour

### Status and attraction type

Status and attraction type both use green, orange and red, so their shape tells them apart. **Status is an outline. Type is a solid fill.** A round red outline means an attraction has closed. A solid red square means it's a roller coaster.

Don't use these colours for anything else. A filter that picks a status is shown in the site's accent colour when it's on. Maintenance notices use Citizen's warning, destructive and success colours.

The infobox's record badge is the one exception. It's tinted gold, silver or bronze for first to third, with the rank in words beside it.

| Type | Token | Value |
| --- | --- | --- |
| Roller coaster | `--t-type-coaster` | `#e73235` |
| Ride | `--t-type-ride` | `#f38f1a` |
| Water slide | `--t-type-slide` | `#3b6db4` |
| Park | `--t-type-park` | Citizen's accent green |

The first three were chosen so that people with the common kinds of colour blindness can tell them apart. Use the exact values in both light and dark mode.

Park green is too close to ride orange for some readers. Use it as decoration beside the word "Parks". Where a reader has to tell parks from attractions, such as on a map, give parks a different shape as well.

Always put a word or a number beside a type colour. A legend with a tooltip isn't enough. Where two type colours touch, separate them with a 1px line in `--color-surface-0`.

### Everything else

Green is for the site's own interface and for what's selected. Links in content are blue (`#36c`), including ones the reader has visited.

Don't let two states share one property. If being selected and needing attention both change the border, neither is clear.

## Type

- Anything people read at length or operate is at least 1rem. `t-facet` and `t-segmented` are slightly smaller, to line up with the text beside them.
- Keep 0.75rem for short labels.
- If something is hard to read, make the text bigger and raise the contrast. More padding doesn't help, and some of our readers and editors have low vision.
- Use sentence case everywhere, and never all capitals.

A page that exists to show one thing, such as a year's total, can set that one thing very large, at up to 6.5rem. Keep everything else on the page at normal sizes, with section headings at 28px. Articles keep Citizen's own heading sizes.

## Layout

### When to draw a box

Give something a border, a medium corner radius and a `--color-surface-1` background when it's an object in its own right:

- it sits in a grid beside others like it
- it holds a photo, a map or a colour that needs an edge
- the site already boxes that kind of thing, as it does infoboxes and photo cards

`t-card` and the navigation boxes at the foot of a page keep the border but have no background.

Don't box a whole section, a list that is the section, or a row inside something else. To check, cover the border with your hand. If you can't tell where the object ends, it needs one.

Never put a box inside a box. To separate things inside one, try these in order and stop at the first that works: space, alignment, a dividing line, a change of background.

Inputs, buttons and lists that people pick from keep their own edges. A list has one edge around it, with lines between the rows.

### Lists and steps

Start each row with the field that's always there, usually the one the list is ordered by. A column of photos can come first if it has a fixed width and shows a placeholder when there's no photo.

Put a follow-up question below the answer it depends on. Once a step is answered, collapse it to one line.

### Empty states

When there's no photo, figure or history yet, show the outline of what would be there, with the action that adds it. Don't hide the gap.

### Menus and dialogs

Anything that floats over the page is frosted with `backdrop-filter: blur( 16px ) saturate( 140% )`. Cards, rows and infoboxes are solid.

## Charts

Put one sentence above the chart that says what it shows, such as "Peaked at 493 attractions opened in 2017." Include the full figures as text in the page, so the chart can be read without JavaScript and by a screen reader.

## Page headers

If people write a page, keep Citizen's full header and footer. If a module or gadget writes it, add the class `cp-module-page`, which gives it a simpler header and removes the page footer. Below the description, say in one sentence where the content comes from and what to edit.

## Motion

Use motion to show what changed or where something went. To check, take the animation away. If nothing is lost, leave it out. Don't animate things as they first appear or as the reader scrolls, and don't use bounces or counting numbers.

| What's changing | Token |
| --- | --- |
| Colour, border or background | `--transition-hover` |
| Position or size | `--transition-duration-medium` with `--transition-timing-function-ease` |
| Something appearing | `--transition-menu` |

- Keep everything under 250ms.
- Animate something only while it's still the same thing. A first load or a resize should happen at once.
- While new results load, keep the old ones on screen. Dim them after 200ms, stop them being clicked, and set `aria-busy`.
- Citizen turns off animation for readers who ask for less motion and on slower devices. Your script has to check for both before it measures or scrolls smoothly. Replace a spinner with words.
- Don't wait for `transitionend` in a script, because it doesn't always fire. Use a timer.
- Safari can't animate to or from an `auto` size. `Common.js` has a helper for `<details>`.

## Accessibility

- Everything has to work with a keyboard and on a touchscreen. Never put something only in a tooltip or behind a hover.
- Give focus a visible outline with `:focus-visible`.
- Don't use colour as the only way to tell things apart.
- MediaWiki removes `aria-current` from module output. Mark the current page with hidden text instead, using `t-visually-hidden`.

## Writing

This is for interface text, messages and documentation. Articles follow the wiki's Manual of Style.

Someone who knows the subject should be able to read it once and know what to do.

- Say what the reader does, then what happens.
- When you refuse something, start with what they can do next.
- Use the words you'd say out loud, and say who does what.
- Give the real number, name or error, and check it against the code.
- Say where generated content comes from and what to edit to change it. Don't say a page updates itself.
- Give a share the way a person would, such as "a fifth", with the figure beside it.
- Explain a technical term or leave it out. Module names and database terms don't belong in text readers see.
- Say sorry once, and only for our own mistakes.
- Avoid idioms, because English isn't every reader's first language.
- Use British spelling.

Error messages, policies and maintenance notices are plain, with no jokes. Help pages can be a little warmer, as long as nobody misses anything if they don't get the joke.
