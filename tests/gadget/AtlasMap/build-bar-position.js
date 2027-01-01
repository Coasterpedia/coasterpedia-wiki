/*
 * Regenerates bar-position.html.
 *
 *     node Gadgets/AtlasMap-harness/build-bar-position.js
 *
 * Third page in the sequence. overlay-bar.html settled that the band sits ON
 * the map, bare; collapsed-bar.html settled that collapsing earns nothing once
 * the band fits on one line. This page takes the three things still open:
 *
 *   1. Does this scope need collapsing at all? Measured, not guessed -- a band
 *      whose children all share an offsetTop is one line, and one line stays.
 *   2. The hard case, 340px with three types, where it genuinely does not fit:
 *      summary line, filter pill, or a column down the right edge.
 *   3. What a one-type scope should show, given that today it shows nothing.
 *
 * Two fixes to F are folded in and are not offered as choices, because the old
 * behaviour was simply wrong:
 *
 *   - the trigger no longer changes size or label when it opens, so the chevron
 *     stays under the pointer that just pressed it;
 *   - open, the controls are a frosted sheet rather than bare chips. Bare is
 *     right for one or two chips at rest; four controls in a block is a menu,
 *     and menus frost.
 *
 * The readout under each map reports the share of the canvas AREA the controls
 * cover, which is the only way to compare a band across the top against a
 * column down the side.
 *
 * The prototype CSS is in PROTO. Nothing on this page ships.
 */
'use strict';

const fs = require( 'fs' );
const path = require( 'path' );

const root = path.join( __dirname, '..', '..' );
const read = ( p ) => fs.readFileSync( path.join( root, p ), 'utf8' );

const TOKENS = [
	'Design/tokens/colors.css',
	'Design/tokens/typography.css',
	'Design/tokens/spacing.css',
	'Design/tokens/borders.css',
	'Design/tokens/fonts.css',
	'Design/tokens/motion.css',
	'Design/tokens/elevation.css',
	'Citizen.css',
];

const PROTO = `
/* ══ PROTOTYPE — not deployed ═══════════════════════════════════════════════

   Carried over settled: the band leaves the flow, the canvas grows by its
   height, nothing is painted behind the controls at rest. */

.cp-imap[ data-bar ] .cp-imap-inner {
	position: relative;
}

.cp-imap[ data-bar ] .cp-imap-bar {
	position: absolute;
	background: none;
	z-index: 1001;
	/* The band no longer fills its edge once it is a single pill or a short
	   column, so it must not swallow clicks meant for the map beside it. */
	pointer-events: none;
}

.cp-imap[ data-bar ] .cp-imap-bar > * {
	pointer-events: auto;
}

.cp-imap[ data-bar ] .cp-imap-canvas {
	border-top: 0;
	flex: 1 1 calc( 250px + var( --cp-imap-bar-h, 0px ) );
}

/* ── Along the top ──────────────────────────────────────────────────────── */

.cp-imap[ data-bar='top' ] .cp-imap-bar {
	inset: 0 0 auto;
	align-items: flex-start;
}

.cp-imap[ data-bar='top' ] .leaflet-top {
	top: var( --cp-imap-bar-h, 0px );
}

/* ── Down the right ─────────────────────────────────────────────────────────
   The map is short and wide, so the argument for the column is that vertical
   space is the scarce one and horizontal space is not. What it costs instead
   is the right-hand third of a 340px column, and the readout is what settles
   whether that is a better trade -- height alone cannot compare the two. */

.cp-imap[ data-bar='right' ] .cp-imap-bar {
	inset: 0 0 auto auto;
	flex-direction: column;
	/* Stretch, not flex-end. Right-aligned chips of three different widths make
	   a ragged left edge, which is the thing "lead with the constant" exists to
	   stop -- every label starts at a different x and the stack reads as a
	   staircase. Stretched, the column has one edge and the swatches line up. */
	align-items: stretch;
	flex-wrap: nowrap;
	max-height: 100%;
	max-width: 100%;
	overflow: hidden;
}

.cp-imap[ data-bar='right' ] .cp-imap-facets {
	flex-direction: column;
	align-items: stretch;
	flex: none;
}

/* The count goes to the far edge, so the numbers form a column of their own
   rather than trailing each label at a different x. */
.cp-imap[ data-bar='right' ] .t-facet .t-facet__count {
	margin-left: auto;
}

/* ── Down the right, toggle on top ──────────────────────────────────────────
   The status control leads: it is the coarser filter -- what is on the map at
   all -- and the types refine it, so coarse to fine reads down the column. It
   is also the widest control, which gives the block a stable top edge instead
   of a step in the middle.

   The facets are sized to the WIDEST FACET, not to the toggle. Stretching them
   to the toggle's width was the obvious way to get a consistent column and it
   left about 120px of dead air between "Rides" and its count. A single-column
   grid on a max-content track is the same consistency for free: the track is
   as wide as the longest label needs and no wider, every facet fills it, and
   the result is narrower than the toggle without anything being told to be.

   That also retires the --space-md inset, and with it the degenerate case where
   a scope with no status toggle had nothing to be inset from.

   The status really is first in the DOM here, not re-ordered in CSS: a visual
   order that disagrees with the focus order is a worse bug than the one it
   fixes. */

.cp-imap[ data-bar='right2' ] .cp-imap-bar,
.cp-imap[ data-bar='right3' ] .cp-imap-bar {
	inset: 0 0 auto auto;
	flex-direction: column;
	align-items: flex-end;
	flex-wrap: nowrap;
	max-height: 100%;
	max-width: 100%;
	overflow: hidden;
}

.cp-imap[ data-bar='right2' ] .cp-imap-facets,
.cp-imap[ data-bar='right3' ] .cp-imap-facets {
	display: grid;
	grid-template-columns: max-content;
	align-self: flex-end;
	gap: var( --space-xxs );
}

/* right2 keeps the counts on the far edge, so the numbers read down as a column
   of their own. right3 leaves .t-facet exactly as it is everywhere else on the
   wiki -- count directly after the label -- and lets the slack fall at the end
   of the pill instead. */
.cp-imap[ data-bar='right2' ] .t-facet .t-facet__count {
	margin-left: auto;
}

/* ── The mirrored facet ─────────────────────────────────────────────────────
   The block is right-aligned against the map's edge, so the facet's own
   contents mirror with it: the count leads at the left, the label is pushed
   right, and the swatch ends up on the outside edge next to the marks it keys.
   Reading in, that is quantity then kind then colour.

   row-reverse rather than a grid, because the label is a bare text node between
   the swatch and the count -- an anonymous flex item can be re-ordered, an
   anonymous grid item cannot be placed. And margin-RIGHT on the count, not
   left: in row-reverse the main axis runs right to left, so the count's
   main-start margin is its physical right, and that is the one that opens the
   gap between label and count instead of closing it. */

.cp-imap[ data-bar='right4' ] .cp-imap-bar {
	inset: 0 0 auto auto;
	flex-direction: column;
	align-items: flex-end;
	flex-wrap: nowrap;
	max-height: 100%;
	max-width: 100%;
	overflow: hidden;
}

.cp-imap[ data-bar='right4' ] .cp-imap-facets {
	display: grid;
	grid-template-columns: max-content;
	align-self: flex-end;
	gap: var( --space-xxs );
}

.cp-imap[ data-bar='right4' ] .t-facet {
	flex-direction: row-reverse;
}

.cp-imap[ data-bar='right4' ] .t-facet .t-facet__count {
	margin-right: auto;
}

/* ── Mirrored, widths free ──────────────────────────────────────────────────
   The consistent-width column was a fix for J's ragged edge, but J was ragged
   because the swatch led: shrink-to-fit pills right-aligned put the swatches at
   three different x. Mirrored, that reverses. Right-align the pills and the
   swatch column is straight by construction, and so is the right edge of every
   label, because each label ends where its swatch begins.

   So only the far left goes ragged -- and that edge now carries the counts,
   each sitting against its own label rather than across a gap from it. Nothing
   needs an equal width to hold the alignment together. */

.cp-imap[ data-bar='right5' ] .cp-imap-bar {
	inset: 0 0 auto auto;
	flex-direction: column;
	align-items: flex-end;
	flex-wrap: nowrap;
	max-height: 100%;
	max-width: 100%;
	overflow: hidden;
}

.cp-imap[ data-bar='right5' ] .cp-imap-facets {
	display: flex;
	flex-direction: column;
	align-items: flex-end;
	flex: none;
	gap: var( --space-xxs );
}

/* row-reverse and no auto margin: the count keeps .t-facet's own gap and stays
   with its label. */
.cp-imap[ data-bar='right5' ] .t-facet {
	flex-direction: row-reverse;
}

/* ── The swatch's shape ─────────────────────────────────────────────────────
   "Square means thing" governs the shape of a CONTROL. This is not a control:
   it is a picture of the mark on the map, and the mark is an L.circleMarker.
   A key that does not look like the thing it keys is a weaker key, which is the
   argument for the disc; the argument against is that a disc inside a pill
   reads as one more rounded thing in a row of them. */

.cp-imap[ data-swatch='circle' ] .cp-imap-swatch {
	border-radius: 50%;
}

/* The canvas gains nothing vertically in any column, so it keeps the plain
   basis and the band's height is not part of the sum. */
.cp-imap[ data-bar='right' ] .cp-imap-canvas,
.cp-imap[ data-bar='right2' ] .cp-imap-canvas,
.cp-imap[ data-bar='right3' ] .cp-imap-canvas,
.cp-imap[ data-bar='right4' ] .cp-imap-canvas,
.cp-imap[ data-bar='right5' ] .cp-imap-canvas {
	flex: 1 1 250px;
}

/* Fullscreen lives in the top-right corner, which is where the column now is.
   Zoom is top-left and unaffected. */
.cp-imap[ data-bar='right' ] .leaflet-top.leaflet-right,
.cp-imap[ data-bar='right2' ] .leaflet-top.leaflet-right,
.cp-imap[ data-bar='right3' ] .leaflet-top.leaflet-right,
.cp-imap[ data-bar='right4' ] .leaflet-top.leaflet-right,
.cp-imap[ data-bar='right5' ] .leaflet-top.leaflet-right {
	display: none;
}

.cp-imap[ data-bar='right' ] .leaflet-bottom.leaflet-left,
.cp-imap[ data-bar='right2' ] .leaflet-bottom.leaflet-left,
.cp-imap[ data-bar='right3' ] .leaflet-bottom.leaflet-left,
.cp-imap[ data-bar='right4' ] .leaflet-bottom.leaflet-left,
.cp-imap[ data-bar='right5' ] .leaflet-bottom.leaflet-left {
	bottom: 0;
}

/* ── The disclosure ─────────────────────────────────────────────────────────
   Still not one of the five primitives: a facet is an on/off filter and this
   filters nothing. 4px, because a button is a thing; --font-size-small, the
   same as the controls it reveals. */

.cp-imap-summary {
	display: inline-flex;
	align-items: center;
	gap: var( --space-xxs );
	max-width: 100%;
	padding: 4px 8px 4px 10px;
	border: 1px solid var( --border-color-base );
	border-radius: var( --border-radius-base );
	background-color: var( --color-surface-1 );
	color: var( --color-base );
	font-family: inherit;
	font-size: var( --font-size-small );
	line-height: var( --line-height-xx-small );
	text-align: left;
	cursor: pointer;
}

.cp-imap-summary:hover {
	border-color: var( --border-color-progressive );
	color: var( --color-emphasized );
}

.cp-imap-summary:focus-visible {
	outline: 2px solid var( --color-progressive );
	outline-offset: 1px;
}

/* inline-block, not a flex child: inside the wrapping label the swatches sit
   in running text, and an inline <i> ignores width and height. */
.cp-imap-summary .cp-imap-swatch {
	display: inline-block;
	vertical-align: -1px;
	margin-right: 3px;
}

/* Wraps rather than truncating -- an ellipsis eats the tail, and the tail is
   the status, the filter the reader did not choose. */
.cp-imap-summary__text {
	min-width: 0;
}

.cp-imap-summary__state {
	color: var( --color-subtle );
}

.cp-imap-summary__chevron {
	flex: none;
	margin-left: auto;
	padding-left: var( --space-xxs );
	transition: transform 100ms;
}

.cp-imap-summary[ aria-expanded='true' ] .cp-imap-summary__chevron {
	transform: rotate( 180deg );
}

@media ( prefers-reduced-motion: reduce ) {
	.cp-imap-summary__chevron {
		transition: none;
	}
}

/* The trigger keeps its width and its label when it opens. Swapping it for a
   shorter "Filters" moved the chevron out from under the pointer that had just
   pressed it -- the control ran away from the click. */
.cp-imap[ data-collapse ] .cp-imap-summary {
	width: 100%;
}

.cp-imap[ data-collapse='pill' ] .cp-imap-summary {
	width: auto;
}

/* ── The open sheet ────────────────────────────────────────────────────────
   Bare is right for the resting state, where one or two opaque chips sit over
   the map. Open, this is four controls in a block -- a menu, and menus frost.
   The tint carries the contrast; the blur only makes the ground stop competing. */

.cp-imap-panel {
	display: flex;
	flex-wrap: wrap;
	align-items: center;
	gap: var( --space-xxs ) var( --space-xs );
	width: 100%;
	margin-top: var( --space-xxs );
	padding: var( --space-xs );
	border: 1px solid var( --border-color-base );
	border-radius: var( --border-radius-medium );
	background: color-mix( in srgb, var( --color-surface-0 ) 82%, transparent );
	backdrop-filter: var( --backdrop-filter-frosted-glass );
	-webkit-backdrop-filter: var( --backdrop-filter-frosted-glass );
	box-shadow: 0 6px 20px rgba( 0, 0, 0, 0.28 );
}

@media ( prefers-reduced-transparency: reduce ) {
	.cp-imap-panel {
		backdrop-filter: none;
		-webkit-backdrop-filter: none;
		background: var( --color-surface-0 );
	}
}

@supports not ( ( backdrop-filter: blur( 1px ) ) or ( -webkit-backdrop-filter: blur( 1px ) ) ) {
	.cp-imap-panel {
		background: var( --color-surface-0 );
	}
}

.cp-imap[ data-collapse ]:not( [ data-open ] ) .cp-imap-panel {
	display: none;
}

/* ── One type ──────────────────────────────────────────────────────────────
   Nothing to filter, so nothing here is a control: it is the key to the marks,
   and it says so by not being pressable. Same swatch, same type name, same
   size as the facet it replaces. */

.cp-imap-legend {
	display: inline-flex;
	align-items: center;
	gap: var( --space-xxs );
	padding: 4px 10px;
	border: 1px solid var( --border-color-base );
	border-radius: var( --border-radius-base );
	background-color: var( --color-surface-1 );
	color: var( --color-base );
	font-size: var( --font-size-small );
	line-height: var( --line-height-xx-small );
}

.cp-imap-legend__count {
	color: var( --color-subtle );
	font-variant-numeric: tabular-nums;
}
/* ══ end prototype ═════════════════════════════════════════════════════════ */
`;

// ── markup ─────────────────────────────────────────────────────────────────

const IKINDS = {
	coaster: { plural: 'Coasters', one: 'coaster', many: 'coasters', swatch: 'var(--cp-atlas-coaster)' },
	ride: { plural: 'Rides', one: 'ride', many: 'rides', swatch: 'var(--cp-atlas-ride)' },
	slide: { plural: 'Water slides', one: 'water slide', many: 'water slides', swatch: 'var(--cp-atlas-slide)' },
};

const CHEVRON = '<svg class="cp-imap-summary__chevron" width="12" height="12" ' +
	'viewBox="0 0 12 12" aria-hidden="true"><path d="M2.5 4.5 6 8l3.5-3.5" ' +
	'fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" ' +
	'stroke-linejoin="round"/></svg>';

const swatch = ( key ) =>
	'<i class="cp-imap-swatch" style="background:' + IKINDS[ key ].swatch + '"></i>';

const ifacet = ( key, n ) =>
	'<button class="t-facet" aria-pressed="true">' + swatch( key ) +
	IKINDS[ key ].plural + '<span class="t-facet__count">' + n + '</span></button>';

const segmented = () =>
	'<div class="t-segmented cp-imap-status" role="group" aria-label="Status">' +
	'<button class="t-segmented__option" aria-pressed="true">Operating</button>' +
	'<button class="t-segmented__option" aria-pressed="false">Everything</button>' +
	'</div>';

function summaryLabel( kinds, status, mode ) {
	if ( mode === 'pill' ) {
		return '<span class="cp-imap-summary__text">Filter</span>';
	}
	const parts = kinds.map( ( k ) => {
		const spec = IKINDS[ k[ 0 ] ];
		return swatch( k[ 0 ] ) + k[ 1 ] + ' ' + ( k[ 1 ] === 1 ? spec.one : spec.many );
	} );
	return '<span class="cp-imap-summary__text">' + parts.join( ', ' ) +
		( status ? '<span class="cp-imap-summary__state"> &middot; operating</span>' : '' ) +
		'</span>';
}

/**
 * @param {Object} o  id; kinds; status; bar 'top'|'right'; collapse
 *                    'all'|'pill'|null; legend: one type, nothing to filter;
 *                    fixed: mimic the narrow column's definite height
 * @return {string}
 */
function imap( o ) {
	const facets = '<div class="cp-imap-facets">' +
		o.kinds.map( ( k ) => ifacet( k[ 0 ], k[ 1 ] ) ).join( '' ) + '</div>';
	// Status first in the DOM for the toggle-on-top columns, so the focus order
	// matches what the reader sees rather than being re-ordered under them in CSS.
	const controls = ( o.legend ?
		'<span class="cp-imap-legend">' + swatch( o.kinds[ 0 ][ 0 ] ) +
			IKINDS[ o.kinds[ 0 ][ 0 ] ].plural +
			'<span class="cp-imap-legend__count">' + o.kinds[ 0 ][ 1 ] + '</span></span>' :
		( o.bar || '' ).indexOf( 'right' ) === 0 && o.bar !== 'right' ?
			( o.status ? segmented() : '' ) + facets :
			facets + ( o.status ? segmented() : '' ) );

	const inner = o.collapse ?
		'<button class="cp-imap-summary" aria-expanded="false">' +
			summaryLabel( o.kinds, o.status, o.collapse ) + CHEVRON + '</button>' +
		'<div class="cp-imap-panel">' + controls + '</div>' :
		controls;

	return '<div class="frame' + ( o.fixed ? ' frame--fixed' : '' ) + '">\n' +
		'<div class="cp-imap" id="' + o.id + '" data-bar="' + ( o.bar || 'top' ) + '"' +
		( o.collapse ? ' data-collapse="' + o.collapse + '"' : '' ) +
		( o.swatch ? ' data-swatch="' + o.swatch + '"' : '' ) +
		( o.empty ? ' data-empty="1"' : '' ) + '>\n' +
		'\t<div class="cp-imap-inner">\n' +
		'\t\t<div class="cp-imap-bar">' + ( o.empty ? '' : inner ) + '</div>\n' +
		'\t\t<div class="cp-imap-canvas"></div>\n' +
		'\t</div>\n</div>\n' +
		'<div class="readout" data-for="' + o.id + '"></div>\n' +
		'</div>';
}

const POINTS = [
	{ t: 'coaster', y: 56.14710, x: 10.19280, h: false },
	{ t: 'coaster', y: 56.14650, x: 10.19410, h: false },
	{ t: 'coaster', y: 56.14620, x: 10.19440, h: false },
	{ t: 'coaster', y: 56.14580, x: 10.19320, h: true },
	{ t: 'ride', y: 56.14752, x: 10.19248, h: false },
];

const K3 = [ [ 'coaster', 4 ], [ 'ride', 1 ], [ 'slide', 2 ] ];
const K2 = [ [ 'coaster', 4 ], [ 'ride', 1 ] ];
const K1 = [ [ 'slide', 2 ] ];

const html = ( () => {
	const S = [];

	S.push( '<h1>1 &mdash; Does this scope need collapsing at all?</h1>\n' +
		'<p class="note">All four are the open band. The rule is measured, not ' +
		'guessed: if every control shares an offsetTop the band is one line, and a ' +
		'band that already fitted is never worth a press. The badge under each map ' +
		'says which way the rule went.</p>\n' +
		'<div class="row">\n' +
		[
			{ id: 'fit-3', w: 340, h: 'Three types + status, 340px',
				n: 'Wraps to three lines. This is the case that needs an answer.',
				kinds: K3, status: true, fixed: true },
			{ id: 'fit-2', w: 340, h: 'Two types, all operating, 340px',
				n: 'No status toggle, because nothing here is historic. Two chips fit, ' +
					'so it stays open &mdash; your water-park case one step up.',
				kinds: K2, status: false, fixed: true },
			{ id: 'fit-1', w: 340, h: 'One type, 340px',
				n: 'Nothing to filter. Today <code>hasChrome()</code> is false and the ' +
					'band does not render at all &mdash; section 3.',
				kinds: K1, status: false, legend: true, fixed: true },
			{ id: 'fit-720', w: 720, h: 'Two types + status, 720px',
				n: 'One line at this width, so it stays open. This is the case we agreed on.',
				kinds: K2, status: true, fixed: false },
		].map( ( c ) =>
			'<div class="col" style="--w:' + c.w + 'px"><h2>' + c.h + '</h2>\n' +
			'<p class="sub">' + c.n + '</p>\n' + imap( c ) + '</div>'
		).join( '\n' ) + '\n</div>' );

	S.push( '<h1>2 &mdash; The hard case: 340px, three types</h1>\n' +
		'<p class="note">The only scope where something has to give. Press a trigger: ' +
		'it keeps its width and its label, so the chevron stays where your pointer ' +
		'left it, and the controls arrive as a frosted sheet below rather than as ' +
		'bare chips. Escape or a click on the map closes it.</p>\n' +
		'<div class="row" style="--w:340px">\n' +
		[
			{ id: 'hard-f', h: 'F &mdash; summary line',
				n: 'The resting line is the legend and the applied filter. Full width, ' +
					'so the chevron is a fixed target at the right edge.',
				collapse: 'all' },
			{ id: 'hard-g', h: 'G &mdash; filter pill',
				n: 'Cheapest, and the only one that says nothing about what is on the ' +
					'map or that Operating is already hiding rows.',
				collapse: 'pill' },
			{ id: 'hard-j', h: 'J &mdash; column down the right',
				n: 'The first pass: every control at its own width. Never collapses, and ' +
					'fullscreen has to move &mdash; the column is sitting in its corner.',
				bar: 'right' },
			{ id: 'hard-j2', h: 'J2 &mdash; toggle on top, counts on the edge',
				n: 'Facets sized to the widest facet, not to the toggle, so the column is ' +
					'consistent without the dead air. Counts pushed to the far edge, ' +
					'reading down as a column of numbers.',
				bar: 'right2' },

		].map( ( c ) =>
			'<div class="col"><h2>' + c.h + '</h2>\n<p class="sub">' + c.n + '</p>\n' +
			imap( Object.assign( { kinds: K3, status: true, fixed: true }, c ) ) + '</div>'
		).join( '\n' ) + '\n</div>' );

	S.push( '<h1>3 &mdash; One type: nothing, or a key?</h1>\n' +
		'<p class="note">A park whose only mapped attractions are two operating water ' +
		'slides. There is no filter to offer and no status to switch, so the question ' +
		'is only whether the reader is told what the blue dots are.</p>\n' +
		'<div class="row" style="--w:340px">\n' +
		[
			{ id: 'one-none', h: 'Today &mdash; no band',
				n: '<code>hasChrome()</code> returns false. Correct that there is no ' +
					'control, but the colour is now unexplained on the one surface that ' +
					'never had a legend anywhere else.',
				empty: true },
			{ id: 'one-legend', h: 'A legend, not a facet',
				n: 'Same swatch, same name, same size &mdash; and not pressable, which ' +
					'is what keeps it from reading as a filter that does nothing.',
				legend: true },
		].map( ( c ) =>
			'<div class="col"><h2>' + c.h + '</h2>\n<p class="sub">' + c.n + '</p>\n' +
			imap( Object.assign( { kinds: K1, status: false, fixed: true }, c ) ) + '</div>'
		).join( '\n' ) + '\n</div>' );

	S.push( '<h1>4 &mdash; Inside the facet</h1>\n' +
		'<p class="note">The block is right-aligned against the map&rsquo;s edge, so ' +
		'the question is whether the facet&rsquo;s contents should mirror with it &mdash; ' +
		'count leading at the left, label pushed right, swatch on the outside edge next ' +
		'to the marks it keys. And whether that swatch should be a disc, since what it ' +
		'depicts is an <code>L.circleMarker</code> and not a square.</p>\n' +
		'<div class="row" style="--w:340px">\n' +
		[
			{ id: 'in-a', h: 'J2 &mdash; as built',
				n: 'Swatch, label, count on the far edge. Square swatch.',
				bar: 'right2' },
			{ id: 'in-b', h: 'J2, disc swatch',
				n: 'Same order, and the key now looks like the mark it keys.',
				bar: 'right2', swatch: 'circle' },
			{ id: 'in-c', h: 'J4 &mdash; mirrored',
				n: 'Count leads, label right-aligned against the swatch, swatch outermost. ' +
					'Reading inward: quantity, kind, colour.',
				bar: 'right4' },
			{ id: 'in-d', h: 'J4, disc swatch',
				n: 'Both changes together &mdash; the one to judge against the row above.',
				bar: 'right4', swatch: 'circle' },
			{ id: 'in-e', h: 'J5 &mdash; mirrored, widths free',
				n: 'No equal width at all. The swatches still line up because the pills ' +
					'are right-aligned, and so does every label&rsquo;s right edge; only ' +
					'the counts go ragged, each against its own label.',
				bar: 'right5', swatch: 'circle' },
			{ id: 'in-top', h: 'The open top band, disc swatch',
				n: 'The shape question is not only the column&rsquo;s: wherever the band ' +
					'stays open, the same swatch keys the same marks.',
				bar: 'top', swatch: 'circle' },
		].map( ( c ) =>
			'<div class="col"><h2>' + c.h + '</h2>\n<p class="sub">' + c.n + '</p>\n' +
			imap( Object.assign( { kinds: K3, status: true, fixed: true }, c ) ) + '</div>'
		).join( '\n' ) + '\n</div>' );

	return S.join( '\n' );
} )();

const HARNESS = `
body {
	margin: 0;
	padding: 20px 20px 80px;
	background: var( --color-surface-0 );
	color: var( --color-base );
	font: var( --font-size-medium )/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
}

h1 {
	color: var( --color-emphasized );
	font-size: var( --font-size-large );
	margin: 40px 0 4px;
	padding-top: 20px;
	border-top: 1px solid var( --border-color-base );
}

h2 {
	color: var( --color-emphasized );
	font-size: var( --font-size-small );
	font-weight: 600;
	margin: 22px 0 2px;
}

p.note, p.sub {
	color: var( --color-subtle );
	font-size: var( --font-size-small );
	max-width: 64ch;
	margin: 4px 0 0;
}

p.sub {
	min-height: 4.2em;
	margin: 0 0 8px;
}

code {
	font-family: monospace;
	font-size: 0.92em;
	color: var( --color-emphasized );
}

.row {
	display: flex;
	flex-wrap: wrap;
	gap: 20px;
	align-items: flex-start;
}

.col {
	width: var( --w, 340px );
	max-width: 100%;
}

.frame .cp-imap {
	border: 1px solid var( --border-color-base );
	border-radius: var( --border-radius-medium );
	overflow: hidden;
}

.frame--fixed .cp-imap {
	height: 320px;
}

.readout {
	color: var( --color-placeholder );
	font-size: var( --font-size-x-small );
	font-variant-numeric: tabular-nums;
	padding-top: 4px;
}

.readout b {
	color: var( --color-subtle );
	font-weight: 500;
}

.verdict {
	display: inline-block;
	margin-top: 4px;
	padding: 2px 8px;
	border-radius: var( --border-radius-base );
	background: var( --background-color-progressive-subtle );
	color: var( --color-emphasized );
	font-size: var( --font-size-x-small );
	font-weight: 500;
}

#bar {
	display: flex;
	gap: 8px;
	align-items: center;
	flex-wrap: wrap;
	padding-bottom: 12px;
}
`;

const SCRIPT = `
var L = window.L;
var ESRI = 'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/';
var CANVAS = {
	dark: { base: 'World_Dark_Gray_Base', ref: 'World_Dark_Gray_Reference' },
	light: { base: 'World_Light_Gray_Base', ref: 'World_Light_Gray_Reference' }
};
var DETAIL_URL = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
var POINTS = ${ JSON.stringify( POINTS ) };
var maps = [];

function prefersDark() {
	return document.documentElement.classList.contains( 'skin-theme-clientpref-night' );
}

function cssVar( el, name, fallback ) {
	var v = getComputedStyle( el ).getPropertyValue( name );
	return ( v && v.trim() ) || fallback;
}

function applyTiles( m ) {
	var dark = prefersDark();
	var detail = m.map.getZoom() >= 15;
	var key = ( detail ? 'detail' : 'canvas' ) + ( dark ? ':dark' : ':light' );
	if ( m.tileKey === key ) { return; }
	m.tileKey = key;
	if ( m.base ) { m.map.removeLayer( m.base ); m.base = null; }
	if ( m.ref ) { m.map.removeLayer( m.ref ); m.ref = null; }
	if ( detail ) {
		m.base = L.tileLayer( DETAIL_URL, { maxNativeZoom: 19, maxZoom: 20,
			attribution: '&copy; OpenStreetMap contributors' } ).addTo( m.map );
	} else {
		var set = CANVAS[ dark ? 'dark' : 'light' ];
		m.base = L.tileLayer( ESRI + set.base + '/MapServer/tile/{z}/{y}/{x}',
			{ maxNativeZoom: 16, maxZoom: 20,
			  attribution: 'Esri, HERE, Garmin, &copy; OpenStreetMap contributors' } ).addTo( m.map );
		m.ref = L.tileLayer( ESRI + set.ref + '/MapServer/tile/{z}/{y}/{x}',
			{ maxNativeZoom: 16, maxZoom: 20, opacity: 0.85 } ).addTo( m.map );
	}
	m.el.classList.toggle( 'cp-map-tiles-inverted', detail && dark );
}

function draw( m ) {
	var c = {
		coaster: cssVar( m.el, '--cp-atlas-coaster', '#e73235' ),
		ride: cssVar( m.el, '--cp-atlas-ride', '#f38f1a' ),
		slide: cssVar( m.el, '--cp-atlas-slide', '#3b6db4' ),
		ground: cssVar( m.el, '--color-surface-0', '#fff' )
	};
	m.marks.clearLayers();
	POINTS.forEach( function ( p ) {
		var col = c[ p.t ];
		m.marks.addLayer( L.circleMarker( [ p.y, p.x ], {
			radius: p.h ? 4.5 : 5, weight: 2,
			color: p.h ? col : c.ground,
			fillColor: p.h ? c.ground : col,
			fillOpacity: 1
		} ) );
	} );
}

/* Is the band one line?  Every visible control sharing an offsetTop is the only
   test that does not hard-code a width, a font size or a facet count -- all
   three of which change with the scope and with the reader's settings. */
function isOneLine( m ) {
	var kids = Array.prototype.filter.call( m.bar.children, function ( el ) {
		return el.offsetParent !== null;
	} );
	if ( kids.length < 2 ) { return true; }
	var top = kids[ 0 ].offsetTop;
	return kids.every( function ( el ) { return el.offsetTop === top; } );
}

/* The share of the canvas the controls cover, by AREA. A band across the top
   and a column down the side cannot be compared on height, and height is what
   made the column look free. */
function footprint( m ) {
	var kids = Array.prototype.filter.call( m.bar.children, function ( el ) {
		return el.offsetParent !== null;
	} );
	if ( !kids.length ) { return { w: 0, h: 0 }; }
	var l = Infinity, t = Infinity, r = -Infinity, b = -Infinity;
	kids.forEach( function ( el ) {
		var k = el.getBoundingClientRect();
		l = Math.min( l, k.left ); t = Math.min( t, k.top );
		r = Math.max( r, k.right ); b = Math.max( b, k.bottom );
	} );
	return { w: Math.round( r - l ), h: Math.round( b - t ) };
}

/* Two numbers, because one of them lies.
   BOX is the bounding box the controls claim -- what the reader reads as
   "taken". INK is the sum of the control rectangles themselves. They are the
   same figure for a solid band across the top, and they diverge for a column
   whose rows are narrower than its widest row: real map shows inside the box.
   Reporting only the box made narrowing the facets look free of charge, and
   reporting only the ink would let a scattered layout claim ground it has in
   fact broken up. */
function coverage( m ) {
	var canvas = m.canvas.getBoundingClientRect();
	if ( !canvas.width || !canvas.height ) { return { box: 0, ink: 0 }; }
	var area = canvas.width * canvas.height;
	var f = footprint( m );
	var ink = 0;
	Array.prototype.forEach.call( m.bar.querySelectorAll( '.t-facet, .t-segmented, .cp-imap-summary, .cp-imap-legend' ),
		function ( el ) {
			var r = el.getBoundingClientRect();
			ink += r.width * r.height;
		} );
	return {
		box: Math.round( f.w * f.h / area * 100 ),
		ink: Math.round( ink / area * 100 )
	};
}

function measure( m ) {
	var h = m.bar ? m.bar.offsetHeight : 0;
	m.el.style.setProperty( '--cp-imap-bar-h', ( m.right ? 0 : m.restH !== undefined ? m.restH : h ) + 'px' );
	return h;
}

/* Reserves the resting footprint, never the open one: opening is transient, and
   refitting on it would jerk the map away every time a control was reached for.
   The right-hand column pads the side it occupies instead of the top. */
function fit( m ) {
	var b = L.latLngBounds( POINTS.map( function ( p ) { return [ p.y, p.x ]; } ) );
	m.map.fitBounds( b, {
		paddingTopLeft: m.right ? [ 24, 24 ] : [ 24, m.restH + 24 ],
		paddingBottomRight: m.right ? [ m.restW + 24, 24 ] : [ 24, 24 ],
		maxZoom: 15,
		animate: false
	} );
}

function readout( m ) {
	var canvas = Math.round( m.canvas.getBoundingClientRect().height );
	var f = footprint( m );
	var c = coverage( m );
	var bits = 'outer <b>' + Math.round( m.el.getBoundingClientRect().height ) +
		'px</b> &middot; canvas <b>' + canvas + 'px</b> &middot; controls <b>' +
		f.w + '&times;' + f.h + 'px</b> &middot; box <b>' + c.box +
		'%</b> &middot; ink <b>' + c.ink + '%</b>';
	m.readout.innerHTML = bits +
		( m.verdict ? '<br><span class="verdict">' + m.verdict + '</span>' : '' );
}

function setOpen( m, open ) {
	if ( !m.trigger ) { return; }
	m.el.toggleAttribute( 'data-open', open );
	m.trigger.setAttribute( 'aria-expanded', open ? 'true' : 'false' );
}

function build( el ) {
	var m = {
		el: el,
		right: ( el.getAttribute( 'data-bar' ) || '' ).indexOf( 'right' ) === 0,
		bar: el.querySelector( '.cp-imap-bar' ),
		canvas: el.querySelector( '.cp-imap-canvas' ),
		trigger: el.querySelector( '.cp-imap-summary' ),
		readout: document.querySelector( '.readout[data-for="' + el.id + '"]' )
	};

	/* Measured before the map exists, on the real DOM at its real width -- the
	   whole point is that nothing here is predicted from a breakpoint. The
	   footprint, not the bar element: the bar spans its edge whatever is in it,
	   so a lone pill would otherwise reserve the full width. */
	var f = footprint( m );
	m.restH = f.h;
	m.restW = f.w;
	if ( !el.hasAttribute( 'data-collapse' ) && !m.right && !el.hasAttribute( 'data-empty' ) ) {
		m.verdict = isOneLine( m ) ? 'one line — stays open' : 'wraps — needs an answer';
	}
	measure( m );

	m.map = L.map( m.canvas, {
		worldCopyJump: true, minZoom: 0, maxZoom: 18, scrollWheelZoom: false
	} ).setView( [ 56.1466, 10.1936 ], 16 );
	m.marks = L.layerGroup().addTo( m.map );
	applyTiles( m );
	m.map.on( 'zoomend', function () { applyTiles( m ); } );
	draw( m );
	m.map.whenReady( function () {
		m.map.invalidateSize();
		fit( m );
		readout( m );
	} );

	if ( m.trigger ) {
		m.trigger.addEventListener( 'click', function () {
			var open = !m.el.hasAttribute( 'data-open' );
			maps.forEach( function ( o ) { if ( o !== m ) { setOpen( o, false ); } } );
			setOpen( m, open );
		} );
	}
	m.map.on( 'click', function () { setOpen( m, false ); } );
	maps.push( m );
}

Array.prototype.forEach.call( document.querySelectorAll( '.cp-imap' ), build );

document.addEventListener( 'keydown', function ( e ) {
	if ( e.key === 'Escape' ) {
		maps.forEach( function ( m ) { setOpen( m, false ); } );
	}
} );

document.getElementById( 'theme' ).onclick = function () {
	document.documentElement.classList.toggle( 'theme-dark' );
	document.documentElement.classList.toggle( 'skin-theme-clientpref-night' );
	maps.forEach( function ( m ) { m.tileKey = null; applyTiles( m ); draw( m ); } );
};

var syncing = false;
maps.forEach( function ( m ) {
	m.map.on( 'moveend zoomend', function () {
		readout( m );
		if ( syncing ) { return; }
		syncing = true;
		var c = m.map.getCenter(), z = m.map.getZoom();
		maps.forEach( function ( o ) {
			if ( o !== m ) { o.map.setView( c, z, { animate: false } ); }
		} );
		syncing = false;
	} );
} );
`;

const page = '<!DOCTYPE html>\n' +
	'<html class="theme-dark skin-theme-clientpref-night">\n' +
	'<head>\n<meta charset="utf-8">\n' +
	'<meta name="viewport" content="width=device-width,initial-scale=1">\n' +
	'<title>Infobox map &mdash; where the controls go</title>\n' +
	'<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css">\n' +
	'<style>\n' +
	TOKENS.map( read ).join( '\n' ) + '\n' +
	read( 'Gadgets/cp-primitives/cp-primitives.css' ) + '\n' +
	read( 'Gadgets/AtlasMap/map-chrome-styles.css' ) + '\n' +
	read( 'Gadgets/AtlasMap/infobox-map-styles.css' ) + '\n' +
	PROTO + '\n' + HARNESS +
	'</style>\n</head>\n<body>\n' +
	'<div id="bar">' +
	'<button id="theme" class="t-facet" aria-pressed="false">Toggle theme</button>' +
	'<span class="readout">Every map pans together. <b>Box</b> is the area the ' +
	'controls bound; <b>ink</b> is the area they actually paint. The two agree ' +
	'for a solid band and diverge for a column whose rows are not all its widest.</span>' +
	'</div>\n' + html + '\n' +
	'<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"><\/script>\n' +
	'<script>\n' + SCRIPT + '\n<\/script>\n' +
	'</body>\n</html>\n';

fs.writeFileSync( path.join( __dirname, 'bar-position.html' ), page );
process.stdout.write( 'wrote bar-position.html\n' );
