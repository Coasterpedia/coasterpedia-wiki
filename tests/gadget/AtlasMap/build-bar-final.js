/*
 * Regenerates bar-final.html.
 *
 *     node Gadgets/AtlasMap-harness/build-bar-final.js
 *
 * Fourth and last page in the sequence, and the first that is not a comparison:
 * everything here is one settled layout, with only the hide control still
 * offered two ways.
 *
 * What the three earlier pages settled:
 *
 *   overlay-bar.html    the band sits ON the map, bare -- no frost, because the
 *                       surface tokens and the basemaps are close enough in
 *                       luminance that a tint just reads as a slab
 *   collapsed-bar.html  disclosure costs a press and buys nothing once the
 *                       controls fit
 *   bar-position.html   mirrored facets at their own widths (J5), disc swatches
 *
 * And what this one assumes on top:
 *
 *   - the column IS the narrow layout. No measuring, no offsetTop test, no
 *     disclosure: wide gets the band along the top, narrow gets the column down
 *     the right. Which means it need not be a JS decision at all -- the infobox
 *     already has a selector for the narrow map column, so the two layouts can
 *     be pure CSS and the gadget never has to know which one it is in;
 *   - fullscreen moves under the zoom controls, top-left. That is one line in
 *     map-chrome.js: addFullscreenControl's position, 'topright' to 'topleft';
 *   - the one-type legend keeps the column layout rather than becoming a
 *     special case;
 *   - the disc swatch is everywhere.
 *
 * The open question is what the hide button hides, so that is section 2.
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

   Shared by both layouts: the controls sit on the map, out of the flow, with
   nothing painted behind them. .t-facet and .t-segmented are already opaque,
   so the tiles running to the edge is what ties the controls to the map. */

.cp-imap[ data-bar ] .cp-imap-inner {
	position: relative;
}

.cp-imap[ data-bar ] .cp-imap-bar {
	position: absolute;
	background: none;
	z-index: 1001;
	/* Neither layout fills its edge, so the bar must not swallow clicks meant
	   for the map beside it. */
	pointer-events: none;
}

.cp-imap[ data-bar ] .cp-imap-bar > * {
	pointer-events: auto;
}

/* The swatch depicts an L.circleMarker, so it is a disc. "Square means state"
   governs the shape of a CONTROL; this is a picture of the mark, and a key that
   does not look like the thing it keys is a weaker key.

   .cp-imap-swatch is the map's own class, not a primitive, so this reaches no
   other surface -- but .cp-atlas-swatch has the identical job on
   Coasterpedia:Map and should change with it rather than leaving the two maps
   keying the same markers two different ways. */
.cp-imap-swatch {
	border-radius: 50%;
}

/* ── Wide: the band along the top ──────────────────────────────────────────
   One line at this width, so there is nothing to solve. */

.cp-imap[ data-bar='top' ] .cp-imap-bar {
	inset: 0 0 auto;
	align-items: flex-start;
}

.cp-imap[ data-bar='top' ] .cp-imap-canvas {
	border-top: 0;
	flex: 1 1 calc( 250px + var( --cp-imap-bar-h, 0px ) );
}

.cp-imap[ data-bar='top' ] .leaflet-top {
	top: var( --cp-imap-bar-h, 0px );
}

/* ── Narrow: the column down the right ────────────────────────────────────
   Vertical space is the scarce one on a short wide map, so the controls spend
   width instead. The canvas gains nothing vertically here, so it keeps the
   plain basis. */

.cp-imap[ data-bar='right' ] .cp-imap-bar {
	inset: 0 0 auto auto;
	flex-direction: column;
	align-items: flex-end;
	flex-wrap: nowrap;
	max-height: 100%;
	max-width: 100%;
	overflow: hidden;
}

.cp-imap[ data-bar='right' ] .cp-imap-canvas {
	border-top: 0;
	flex: 1 1 250px;
}

/* Status leads: it is the coarser filter -- what is on the map at all -- and
   the types refine it, so the column reads coarse to fine. It is first in the
   DOM too, not re-ordered in CSS, so the focus order matches. */
.cp-imap[ data-bar='right' ] .cp-imap-toprow {
	display: flex;
	align-items: center;
	gap: var( --space-xxs );
}

/* Widths are free. Mirrored, right-aligned pills put the swatches on one x and
   every label's right edge on another, because each label ends where its own
   swatch begins. Only the counts go ragged, and a ragged edge of two-character
   numbers is not what "lead with the constant" exists to catch -- the fields
   that carry the meaning are the ones that line up. */
.cp-imap[ data-bar='right' ] .cp-imap-facets {
	display: flex;
	flex-direction: column;
	align-items: flex-end;
	flex: none;
	gap: var( --space-xxs );
}

/* row-reverse rather than a grid: the label is a bare text node between the
   swatch and the count, and an anonymous flex item can be re-ordered where an
   anonymous grid item cannot be placed. No auto margin -- the count keeps
   .t-facet's own gap and stays with its label. */
.cp-imap[ data-bar='right' ] .t-facet {
	flex-direction: row-reverse;
}

/* Fullscreen moves to the top-left stack, under zoom, because the column is
   sitting in its corner. In map-chrome.js that is addFullscreenControl's
   options.position: 'topright' becomes 'topleft'. */
.cp-imap[ data-bar='right' ] .leaflet-top.leaflet-right {
	display: none;
}

/* ── The hide control ──────────────────────────────────────────────────────
   Not one of the five primitives, and not the disclosure this page dropped
   either: nothing is hidden behind it at rest. It exists so a reader whose
   attraction is underneath the block can get it out of the way.

   4px and square-ish, because a button is a thing. It keeps its place when the
   rest goes, which is what makes it findable again. */

.cp-imap-hide {
	display: inline-flex;
	align-items: center;
	justify-content: center;
	width: 31px;
	height: 31px;
	flex: none;
	padding: 0;
	border: 1px solid var( --border-color-base );
	border-radius: var( --border-radius-base );
	background-color: var( --color-surface-1 );
	color: var( --color-base );
	cursor: pointer;
}

.cp-imap-hide:hover {
	border-color: var( --border-color-progressive );
	color: var( --color-emphasized );
}

.cp-imap-hide:focus-visible {
	outline: 2px solid var( --color-progressive );
	outline-offset: 1px;
}

/* The glyph changes rather than turning: a rotation implies the panel moves in
   that direction, and it does not -- it goes away. */
.cp-imap-hide__open,
.cp-imap-hide__shut {
	display: inline-flex;
}

.cp-imap-hide[ aria-expanded='true' ] .cp-imap-hide__shut,
.cp-imap-hide[ aria-expanded='false' ] .cp-imap-hide__open {
	display: none;
}

/* ── The same control, in the Leaflet stack ────────────────────────────────
   The other reading of what this button is. Beside the toggle it is a square
   among pills, which is the primitives file being right for the wrong family:
   4px says "thing, not state", but the things it is sitting among are filters
   and it is not one. In the top-left stack it is among zoom and fullscreen,
   which are square, 30px and exactly what it is -- chrome that decides what the
   map shows you, not a filter on the data.

   It also costs the top row nothing: the block goes back to 190px. */

.cp-map-legend-toggle a {
	display: flex;
	align-items: center;
	justify-content: center;
}

.cp-map-legend-toggle a svg {
	fill: currentcolor;
}

.cp-map-legend-toggle.is-off a {
	color: var( --color-subtle );
}

/* Two readings of "hide the legend", which is what section 2 is asking about.
   Neither re-fits the map: the reader hid the block to see what was under it,
   and moving the map at that moment would take away the thing they asked for. */

.cp-imap[ data-hide='facets' ][ data-hidden ] .cp-imap-facets {
	display: none;
}

.cp-imap[ data-hide='all' ][ data-hidden ] .cp-imap-facets,
.cp-imap[ data-hide='all' ][ data-hidden ] .cp-imap-status {
	display: none;
}

/* ── One type ──────────────────────────────────────────────────────────────
   Nothing to filter and no status to switch, so this is a key, not a control,
   and it says so by not being pressable. Same layout, same mirror, same disc:
   a scope with one type is not a reason for a different shape of thing.

   It is .t-chip, not a class of its own -- "one value in a row being scanned,
   neutral, never coloured, never hoverable" is exactly this job, and the 4px
   that says "thing rather than state" comes with it.

   Two overrides, scoped to this surface the way the primitives file says to
   vary one. inline-flex, because the swatch and the mirror need a flex
   container; and --font-size-small, because t-chip's own x-small is for labels
   and this key would otherwise be smaller than the facets it stands in for --
   which is the one direction this wiki does not let a control go.

   The count needs no element: with the row reversed it is simply the head of
   the chip's own text, exactly as it sits beside the label in a facet. */

.cp-imap[ data-bar ] .t-chip {
	display: inline-flex;
	align-items: center;
	flex-direction: row-reverse;
	gap: var( --space-xxs );
	padding: 4px var( --space-xs );
	font-size: var( --font-size-small );
	line-height: var( --line-height-xx-small );
}
/* ══ end prototype ═════════════════════════════════════════════════════════ */
`;

// ── markup ─────────────────────────────────────────────────────────────────

const IKINDS = {
	coaster: { plural: 'Coasters', swatch: 'var(--cp-atlas-coaster)' },
	ride: { plural: 'Rides', swatch: 'var(--cp-atlas-ride)' },
	slide: { plural: 'Water slides', swatch: 'var(--cp-atlas-slide)' },
};

/* The chevron was the first try and it lied: it points up, and the thing it
   hides includes the toggle to its LEFT. These two do not claim a direction.
   The cross is the state it is in -- a panel that is open and can be closed --
   and the funnel is what it becomes once there is nothing open to close. */
const ICON_CLOSE = '<svg width="14" height="14" viewBox="0 0 14 14" aria-hidden="true">' +
	'<path d="M3.5 3.5 10.5 10.5M10.5 3.5 3.5 10.5" fill="none" stroke="currentColor" ' +
	'stroke-width="1.6" stroke-linecap="round"/></svg>';
const ICON_FUNNEL = '<svg width="14" height="14" viewBox="0 0 14 14" aria-hidden="true">' +
	'<path d="M1.8 2.6h10.4L8.2 7.4v3.6l-2.4 1.2V7.4z" fill="none" stroke="currentColor" ' +
	'stroke-width="1.4" stroke-linejoin="round"/></svg>';
/* For the Leaflet stack: the layers glyph every map control uses for "what is
   drawn on this", which is exactly what the block below it decides. */
const ICON_LAYERS = '<svg width="20" height="20" viewBox="0 0 20 20" aria-hidden="true">' +
	'<path d="M10 2.6 17.6 7 10 11.4 2.4 7z" fill="currentColor"/>' +
	'<path d="M3 10.4 10 14.5l7-4.1M3 13.5 10 17.6l7-4.1" fill="none" ' +
	'stroke="currentColor" stroke-width="1.4" stroke-linecap="round" ' +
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

const hideButton = () =>
	'<button class="cp-imap-hide" aria-expanded="true" aria-label="Hide the legend">' +
	'<span class="cp-imap-hide__open">' + ICON_CLOSE + '</span>' +
	'<span class="cp-imap-hide__shut">' + ICON_FUNNEL + '</span></button>';

/**
 * @param {Object} o  id; kinds [[key,count]]; status; bar 'top'|'right';
 *                    hide 'facets'|'all'|null; legend: one type, nothing to
 *                    filter; w: frame width; fixed: definite height
 * @return {string}
 */
function imap( o ) {
	// legend swaps what is INSIDE the type group, not whether the rest of the
	// bar exists. It used to replace the whole bar, which modelled a case that
	// cannot happen: one type says nothing about whether the scope has historic
	// rows, and a product page is usually exactly that pair.
	const facets = '<div class="cp-imap-facets">' +
		( o.legend ?
			'<span class="t-chip">' + swatch( o.kinds[ 0 ][ 0 ] ) +
				o.kinds[ 0 ][ 1 ] + ' ' + IKINDS[ o.kinds[ 0 ][ 0 ] ].plural.toLowerCase() +
				'</span>' :
			o.kinds.map( ( k ) => ifacet( k[ 0 ], k[ 1 ] ) ).join( '' ) ) +
		'</div>';
	// The hide button rides in the top row beside the status. With no status
	// to sit beside it is alone there, which is the same place and the same
	// target -- the row is what is right-aligned, not the toggle.
	const top = o.bar === 'right' ?
		'<div class="cp-imap-toprow">' + ( o.status ? segmented() : '' ) +
			( o.hide === 'row' ? hideButton() : '' ) + '</div>' :
		( o.status ? segmented() : '' );
	const inner = o.bar === 'right' ? top + facets : facets + top;

	return '<div class="frame' + ( o.fixed ? ' frame--fixed' : '' ) +
		'" style="--w:' + ( o.w || 340 ) + 'px">\n' +
		'<div class="cp-imap" id="' + o.id + '" data-bar="' + o.bar + '"' +
		( o.hide ? ' data-hide="all" data-hide-in="' + o.hide + '"' : '' ) + '>\n' +
		'\t<div class="cp-imap-inner">\n' +
		'\t\t<div class="cp-imap-bar">' + inner + '</div>\n' +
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

const BODY = ( () => {
	const S = [];

	S.push( '<h1>1 &mdash; The two layouts</h1>\n' +
		'<p class="note">No decision at runtime: wide is the band along the top, ' +
		'narrow is the column down the right. The infobox already has a selector for ' +
		'the narrow map column, so this can be pure CSS and the gadget never needs to ' +
		'know which one it is in. Fullscreen has moved under the zoom controls.</p>\n' +
		'<div class="row">\n' +
		[
			{ id: 'lay-wide', w: 720, h: 'Vertical layout &mdash; 720px',
				n: 'The band fits on one line here and always has.',
				kinds: K2, status: true, bar: 'top', fixed: false },
			{ id: 'lay-narrow', w: 340, h: 'Narrow map column &mdash; 340px',
				n: 'Three types and a status toggle, the case that wrapped to three lines ' +
					'across the top.',
				kinds: K3, status: true, bar: 'right', hide: 'row', fixed: true },
		].map( ( c ) =>
			'<div class="col" style="--w:' + c.w + 'px"><h2>' + c.h + '</h2>\n' +
			'<p class="sub">' + c.n + '</p>\n' + imap( c ) + '</div>'
		).join( '\n' ) + '\n</div>' );

	S.push( '<h1>2 &mdash; The hide control, or none</h1>\n' +
		'<p class="note">The chevron is gone: it pointed up and hid something to its ' +
		'left. B swaps the glyph for the state instead &mdash; a cross while the block ' +
		'is open, a funnel once there is nothing open to close. C asks whether the ' +
		'button is a filter at all, or map chrome like zoom and fullscreen, and puts it ' +
		'with them. A is the version where the idea is simply dropped.</p>\n' +
		'<div class="row" style="--w:340px">\n' +
		[
			{ id: 'hide-none', h: 'A &mdash; no hide control',
				n: 'The block is 190px wide and always there. Nothing to learn, nothing ' +
					'to find again, and no way past it if it is over the thing you came for.',
				hide: null },
			{ id: 'hide-row', h: 'B &mdash; beside the toggle',
				n: 'Nearest what it controls, and the most findable. Costs the top row ' +
					'35px, and is a 4px square sitting in a row of pills.',
				hide: 'row' },
			{ id: 'hide-ctrl', h: 'C &mdash; in the Leaflet stack',
				n: 'Among zoom and fullscreen, which are square too. Top row back to ' +
					'190px, corner clears completely &mdash; but it is further from the ' +
					'block, and the left stack becomes three buttons.',
				hide: 'ctrl' },
		].map( ( c ) =>
			'<div class="col"><h2>' + c.h + '</h2>\n<p class="sub">' + c.n + '</p>\n' +
			imap( Object.assign( { kinds: K3, status: true, bar: 'right', fixed: true }, c ) ) +
			'</div>'
		).join( '\n' ) + '\n</div>' );

	S.push( '<h1>3 &mdash; The scopes, all in the column</h1>\n' +
		'<p class="note">One layout, whatever the scope has in it. A park with no ' +
		'historic attractions loses the toggle; one with a single type loses the ' +
		'controls entirely and keeps the key.</p>\n' +
		'<div class="row" style="--w:340px">\n' +
		[
			{ id: 'sc-3', h: 'Three types, some historic',
				n: 'Everything present.',
				kinds: K3, status: true, hide: 'row' },
			{ id: 'sc-2', h: 'Two types, all operating',
				n: 'No toggle, so the hide button is alone in the top row &mdash; same ' +
					'place, same target, because the row is what is right-aligned.',
				kinds: K2, status: false, hide: 'row' },
			{ id: 'sc-1', h: 'One type &mdash; a key, not a control',
				n: 'Nothing to filter and nothing to switch. No hide button either: it ' +
					'would be as much chrome as the thing it removes.',
				kinds: K1, status: false, legend: true },
			{ id: 'sc-1s', h: 'One type, some historic &mdash; key plus toggle',
				n: 'The product-page shape. Type and status are separate axes: nothing ' +
					'to filter does not mean nothing to switch, and the key takes the ' +
					'slack the facets would have, so the toggle still sits at the end.',
				kinds: K1, status: true, legend: true, hide: 'row' },
		].map( ( c ) =>
			'<div class="col"><h2>' + c.h + '</h2>\n<p class="sub">' + c.n + '</p>\n' +
			imap( Object.assign( { bar: 'right', fixed: true }, c ) ) + '</div>'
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
var LAYERS_ICON = '<svg width="20" height="20" viewBox="0 0 20 20" aria-hidden="true">' +
	'<path d="M10 2.6 17.6 7 10 11.4 2.4 7z" fill="currentColor"/>' +
	'<path d="M3 10.4 10 14.5l7-4.1M3 13.5 10 17.6l7-4.1" fill="none" ' +
	'stroke="currentColor" stroke-width="1.4" stroke-linecap="round" ' +
	'stroke-linejoin="round"/></svg>';
var FS_ICON = '<svg width="20" height="20" viewBox="0 0 20 20" aria-hidden="true">' +
	'<path fill="currentColor" d="M2 2h6v2H4v4H2V2zm10 0h6v6h-2V4h-4V2zM4 12v4h4v2H2v-6h2z' +
	'm12 0h2v6h-6v-2h4v-4z"/></svg>';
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

/* Box is the rectangle the controls claim; ink is what they actually paint.
   They agree for a solid band and diverge for a column of unequal rows. */
function coverage( m ) {
	var canvas = m.canvas.getBoundingClientRect();
	if ( !canvas.width || !canvas.height ) { return { box: 0, ink: 0 }; }
	var area = canvas.width * canvas.height;
	var f = footprint( m );
	var ink = 0;
	Array.prototype.forEach.call(
		m.bar.querySelectorAll( '.t-facet, .t-segmented, .cp-imap-hide, .t-chip' ),
		function ( el ) {
			if ( el.offsetParent === null ) { return; }
			var r = el.getBoundingClientRect();
			ink += r.width * r.height;
		} );
	return {
		box: Math.round( f.w * f.h / area * 100 ),
		ink: Math.round( ink / area * 100 )
	};
}

function readout( m ) {
	var f = footprint( m );
	var c = coverage( m );
	m.readout.innerHTML = 'canvas <b>' +
		Math.round( m.canvas.getBoundingClientRect().height ) + 'px</b> &middot; controls <b>' +
		f.w + '&times;' + f.h + 'px</b> &middot; box <b>' + c.box +
		'%</b> &middot; ink <b>' + c.ink + '%</b>';
}

/* Reserves the resting footprint on the side the controls are on. Hiding does
   NOT re-fit: the reader cleared the corner to see what was under it, and
   moving the map then would undo exactly that. */
function fit( m ) {
	var b = L.latLngBounds( POINTS.map( function ( p ) { return [ p.y, p.x ]; } ) );
	m.map.fitBounds( b, {
		paddingTopLeft: m.right ? [ 24, 24 ] : [ 24, m.restH + 24 ],
		paddingBottomRight: m.right ? [ m.restW + 24, 24 ] : [ 24, 24 ],
		maxZoom: 15,
		animate: false
	} );
}

function build( el ) {
	var m = {
		el: el,
		right: el.getAttribute( 'data-bar' ) === 'right',
		bar: el.querySelector( '.cp-imap-bar' ),
		canvas: el.querySelector( '.cp-imap-canvas' ),
		hide: el.querySelector( '.cp-imap-hide' ),
		readout: document.querySelector( '.readout[data-for="' + el.id + '"]' )
	};
	var f = footprint( m );
	m.restH = f.h;
	m.restW = f.w;
	if ( !m.right ) { el.style.setProperty( '--cp-imap-bar-h', m.restH + 'px' ); }

	m.map = L.map( m.canvas, {
		worldCopyJump: true, minZoom: 0, maxZoom: 18, scrollWheelZoom: false,
		zoomControl: true
	} ).setView( [ 56.1466, 10.1936 ], 16 );
	m.marks = L.layerGroup().addTo( m.map );

	/* Fullscreen in the top-left stack, under zoom -- the one line that changes
	   in map-chrome.js is this position. */
	var Fs = L.Control.extend( {
		options: { position: m.right ? 'topleft' : 'topright' },
		onAdd: function () {
			var wrap = L.DomUtil.create( 'div', 'leaflet-bar cp-map-fs' );
			var link = L.DomUtil.create( 'a', '', wrap );
			link.href = '#';
			link.title = 'Enter fullscreen';
			link.innerHTML = FS_ICON;
			L.DomEvent.on( link, 'click', L.DomEvent.stop );
			return wrap;
		}
	} );
	m.map.addControl( new Fs() );

	applyTiles( m );
	m.map.on( 'zoomend', function () { applyTiles( m ); } );
	draw( m );
	m.map.whenReady( function () {
		m.map.invalidateSize();
		fit( m );
		readout( m );
	} );

	function setHidden( hidden ) {
		el.toggleAttribute( 'data-hidden', hidden );
		if ( m.hide ) {
			m.hide.setAttribute( 'aria-expanded', hidden ? 'false' : 'true' );
			m.hide.setAttribute( 'aria-label', hidden ? 'Show the legend' : 'Hide the legend' );
		}
		if ( m.ctrlWrap ) {
			m.ctrlWrap.classList.toggle( 'is-off', hidden );
			m.ctrlLink.setAttribute( 'aria-pressed', hidden ? 'false' : 'true' );
			m.ctrlLink.title = hidden ? 'Show the legend' : 'Hide the legend';
		}
		readout( m );
	}

	if ( m.hide ) {
		m.hide.addEventListener( 'click', function () {
			setHidden( !el.hasAttribute( 'data-hidden' ) );
		} );
	}

	/* The same control as a third button under zoom and fullscreen. Same
	   behaviour, same aria; only the family it sits in changes. */
	if ( el.getAttribute( 'data-hide-in' ) === 'ctrl' ) {
		var Legend = L.Control.extend( {
			options: { position: 'topleft' },
			onAdd: function () {
				var wrap = L.DomUtil.create( 'div', 'leaflet-bar cp-map-legend-toggle' );
				var link = L.DomUtil.create( 'a', '', wrap );
				link.href = '#';
				link.title = 'Hide the legend';
				link.setAttribute( 'role', 'button' );
				link.setAttribute( 'aria-pressed', 'true' );
				link.innerHTML = LAYERS_ICON;
				L.DomEvent.on( link, 'click', function ( e ) {
					L.DomEvent.stop( e );
					setHidden( !el.hasAttribute( 'data-hidden' ) );
				} );
				m.ctrlWrap = wrap;
				m.ctrlLink = link;
				return wrap;
			}
		} );
		m.map.addControl( new Legend() );
	}

	maps.push( m );
}

Array.prototype.forEach.call( document.querySelectorAll( '.cp-imap' ), build );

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
	'<title>Infobox map &mdash; the settled layout</title>\n' +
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
	'controls bound; <b>ink</b> is the area they paint.</span>' +
	'</div>\n' + BODY + '\n' +
	'<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"><\/script>\n' +
	'<script>\n' + SCRIPT + '\n<\/script>\n' +
	'</body>\n</html>\n';

fs.writeFileSync( path.join( __dirname, 'bar-final.html' ), page );
process.stdout.write( 'wrote bar-final.html\n' );
