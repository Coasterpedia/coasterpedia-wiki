/*
 * Regenerates collapsed-bar.html.
 *
 *     node Gadgets/AtlasMap-harness/build-collapsed-bar.js
 *
 * overlay-bar.html settled HOW the band sits on the map: bare, no frost, the
 * chips' own surfaces carrying the text. This page asks whether it should be
 * showing at all to begin with.
 *
 * The cost it is answering to: three type facets plus the status toggle wrap to
 * three lines in the 340px map column, which is 117px of a 320px box. Overlaid
 * that is a third of the map with controls on it rather than a third that is
 * not map -- better, but still a third.
 *
 * Every variant below sits on the settled overlay treatment, so the only thing
 * changing between them is what shows before the reader asks:
 *
 *   D  open          overlay-bar.html's winner, unchanged -- the baseline
 *   F  summary line  one line of legend and state, pressed to expand
 *   G  filter pill   one small pill, "Filter", and nothing else
 *   I  status kept   the Operating/Everything toggle stays; types collapse
 *
 * All four are live: press the trigger and the band really opens, over the map
 * rather than pushing it down, so the container height never moves. Escape and
 * a click on the map close it.
 *
 * The prototype CSS is in PROTO, in the shape it would take in
 * infobox-map-styles.css. Nothing else on this page ships.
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

// ── the prototype ──────────────────────────────────────────────────────────

const PROTO = `
/* ══ PROTOTYPE — not deployed ═══════════════════════════════════════════════

   Part one is overlay-bar.html's variant D, carried over unchanged: the band
   leaves the flow, the canvas takes the whole box and grows by the band's
   height, and nothing is painted behind the controls -- .t-facet and
   .t-segmented are already opaque, so the tiles running up to the top edge is
   what ties the controls to the map. */

.cp-imap[ data-bar='over' ] .cp-imap-inner {
	position: relative;
}

.cp-imap[ data-bar='over' ] .cp-imap-bar {
	position: absolute;
	inset: 0 0 auto;
	background: none;
	z-index: 1001;
	/* The band no longer fills the width once it is a single pill, so it must
	   not swallow clicks meant for the map beside it. */
	pointer-events: none;
}

.cp-imap[ data-bar='over' ] .cp-imap-bar > * {
	pointer-events: auto;
}

.cp-imap[ data-bar='over' ] .cp-imap-canvas {
	border-top: 0;
	flex: 1 1 calc( 250px + var( --cp-imap-bar-h, 0px ) );
}

.cp-imap[ data-bar='over' ] .leaflet-top {
	top: var( --cp-imap-bar-h, 0px );
}

/* ── Part two: the disclosure ─────────────────────────────────────────────

   None of the five primitives is a disclosure trigger. .t-facet is wrong --
   a facet is an on/off filter and this filters nothing -- so this is scoped to
   the surface rather than the bare class being redefined. If a collapsed band
   ships, the question to settle first is whether "reveal the controls" is a
   sixth job or whether this stays local to the map.

   4px, not a pill: it is a button, a thing, and that also keeps it from
   reading as one more facet in the row it opens. --font-size-small, the same
   as the controls it reveals; 0.75rem is for labels and this is neither. */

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

/* The counts ARE the legend, so the swatch keys the mark the same way the
   facet's does and the type is always named beside it -- never colour alone. */
.cp-imap-summary .cp-imap-swatch {
	/* inline-block, not the facets' flex child: inside the wrapping label the
	   swatches sit in running text, and an inline <i> ignores width/height --
	   which renders them as nothing at all. */
	display: inline-block;
	vertical-align: -1px;
	margin-right: 3px;
}

/* Wraps rather than truncating. An ellipsis here eats the tail of the line,
   and the tail is "· operating" -- the filter the reader did not choose and
   the one thing the summary exists to disclose. Two lines at 340px is the
   honest outcome; it is still 20% of the map against the open band's 37%. */
.cp-imap-summary__text {
	min-width: 0;
}

/* --color-subtle, because it reports the filter rather than a lifecycle. */
.cp-imap-summary__state {
	color: var( --color-subtle );
}

.cp-imap-summary__chevron {
	flex: none;
	margin-left: 2px;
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

/* Collapsed: the controls are out of the flow entirely, so the band is one
   line high and --cp-imap-bar-h measures that line.

   Keyed on data-collapse='all' rather than on the attribute's presence, so
   variant I's status toggle is never hidden in the first place. Re-showing it
   with a [data-collapse='status'] rule beside a bare-attribute hide does NOT
   work: the hide carries :not([data-open]) and so wins the specificity tie. */
.cp-imap[ data-collapse='all' ]:not( [ data-open ] ) .cp-imap-facets,
.cp-imap[ data-collapse='all' ]:not( [ data-open ] ) .cp-imap-status,
.cp-imap[ data-collapse='status' ]:not( [ data-open ] ) .cp-imap-facets {
	display: none;
}

/* Open, the summary has nothing left to summarise: the facets below it are
   saying the same thing louder. It becomes the header you press to close.
   (The label swap is in the script, not here.) */

.cp-imap[ data-collapse ] .cp-imap-bar {
	align-items: flex-start;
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

function ifacet( key, n ) {
	const k = IKINDS[ key ];
	return '<button class="t-facet" aria-pressed="true">' +
		'<i class="cp-imap-swatch" style="background:' + k.swatch + '"></i>' +
		k.plural + '<span class="t-facet__count">' + n + '</span></button>';
}

function swatch( key ) {
	return '<i class="cp-imap-swatch" style="background:' + IKINDS[ key ].swatch + '"></i>';
}

/**
 * The collapsed label.
 *
 * "4 coasters, 1 ride" and then the status, because the status is a filter the
 * reader did not choose -- a map defaulting to Operating that does not say so
 * is quietly hiding rows. Sentence case throughout; the swatches key the marks
 * and the type is named beside each, never colour alone.
 *
 * @param {Array} kinds  [ [ key, count ] ]
 * @param {string} mode  'full' | 'pill' | 'status'
 * @return {string}
 */
function summaryLabel( kinds, mode ) {
	if ( mode === 'pill' ) {
		return '<span class="cp-imap-summary__text">Filter</span>';
	}
	if ( mode === 'status' ) {
		return kinds.map( ( k ) => swatch( k[ 0 ] ) ).join( '' ) +
			'<span class="cp-imap-summary__text">Types</span>';
	}
	const parts = kinds.map( ( k ) => {
		const spec = IKINDS[ k[ 0 ] ];
		return swatch( k[ 0 ] ) + k[ 1 ] + ' ' + ( k[ 1 ] === 1 ? spec.one : spec.many );
	} );
	return '<span class="cp-imap-summary__text">' + parts.join( ', ' ) +
		'<span class="cp-imap-summary__state"> &middot; operating</span></span>';
}

function imap( o ) {
	const trigger = o.mode ?
		'<button class="cp-imap-summary" aria-expanded="false" data-mode="' + o.mode + '">' +
			summaryLabel( o.kinds, o.mode ) + CHEVRON + '</button>' : '';

	return '<div class="frame' + ( o.fixed ? ' frame--fixed' : '' ) + '">\n' +
		'<div class="cp-imap" id="' + o.id + '" data-bar="over"' +
		( o.collapse ? ' data-collapse="' + o.collapse + '"' : '' ) + '>\n' +
		'\t<div class="cp-imap-inner">\n' +
		'\t\t<div class="cp-imap-bar">' + trigger +
			'<div class="cp-imap-facets">' +
			o.kinds.map( ( k ) => ifacet( k[ 0 ], k[ 1 ] ) ).join( '' ) +
			'</div>' +
			'<div class="t-segmented cp-imap-status" role="group" aria-label="Status">' +
			'<button class="t-segmented__option" aria-pressed="true">Operating</button>' +
			'<button class="t-segmented__option" aria-pressed="false">Everything</button>' +
			'</div>' +
		'</div>\n' +
		'\t\t<div class="cp-imap-canvas"></div>\n' +
		'\t</div>\n</div>\n' +
		'<div class="readout" data-for="' + o.id + '"></div>\n' +
		'</div>';
}

const VARIANTS = [
	{
		key: 'open',
		label: 'D &mdash; open (the baseline)',
		note: 'Everything visible, no trigger. 117px of a 320px column at 340px.',
		collapse: null,
		mode: null,
	},
	{
		key: 'summary',
		label: 'F &mdash; summary line',
		note: 'One line that is the legend and the applied filter, and presses to ' +
			'expand. Nothing is hidden except the controls themselves.',
		collapse: 'all',
		mode: 'full',
	},
	{
		key: 'pill',
		label: 'G &mdash; filter pill',
		note: 'The smallest thing that can be pressed. Cheapest in space, and the ' +
			'only one that loses the legend: nothing says what the colours mean, or ' +
			'that Operating is already filtering.',
		collapse: 'all',
		mode: 'pill',
	},
	{
		key: 'status',
		label: 'I &mdash; status kept, types collapsed',
		note: 'The one filter that is on before the reader touches anything stays ' +
			'out where it can be undone; the types, which are the power feature, ' +
			'go behind the trigger.',
		collapse: 'status',
		mode: 'status',
	},
];

const POINTS = [
	{ t: 'coaster', y: 56.14710, x: 10.19280, n: 'Coaster A', h: false },
	{ t: 'coaster', y: 56.14650, x: 10.19410, n: 'Coaster B', h: false },
	{ t: 'coaster', y: 56.14620, x: 10.19440, n: 'Coaster C', h: false },
	{ t: 'coaster', y: 56.14580, x: 10.19320, n: 'Coaster D', h: true },
	{ t: 'ride', y: 56.14752, x: 10.19248, n: 'Ride A', h: false },
];

// Three types is the case that wraps to three lines, and it is common: any park
// with a water park attached. Two types is the milder one in the screenshot.
const KINDS_3 = [ [ 'coaster', 4 ], [ 'ride', 1 ], [ 'slide', 2 ] ];
const KINDS_2 = [ [ 'coaster', 4 ], [ 'ride', 1 ] ];

const SECTIONS = [
	{
		w: 340,
		title: 'Narrow map column &mdash; 340px, three types',
		note: 'The case that motivates all of this. Press a trigger: the band opens ' +
			'over the map, so the infobox never changes height. Escape or a click on ' +
			'the map closes it.',
		kinds: KINDS_3,
		fixed: true,
	},
	{
		w: 720,
		title: 'Vertical layout &mdash; 720px, two types',
		note: 'Here the open band is one line, 47px of a 250px map. Worth asking ' +
			'whether collapsing earns anything at this width, or whether the trigger ' +
			'is just a press between the reader and a control that already fitted.',
		kinds: KINDS_2,
		fixed: false,
	},
];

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
	max-width: 62ch;
	margin: 4px 0 0;
}

p.sub {
	min-height: 3.4em;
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
var DETAIL_MIN_ZOOM = 15;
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
	var detail = m.map.getZoom() >= DETAIL_MIN_ZOOM;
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
		} ).bindTooltip( p.n, { className: 'cp-map-tip', sticky: true } ) );
	} );
}

function measure( m ) {
	var h = m.bar ? m.bar.offsetHeight : 0;
	if ( h === m.barH ) { return false; }
	m.barH = h;
	m.el.style.setProperty( '--cp-imap-bar-h', h + 'px' );
	return true;
}

/* The fit reserves the COLLAPSED height, never the open one. Opening the band
   is a transient act -- refitting on it would jerk the map out from under the
   reader every time they reached for a control, and again when they closed it. */
function fit( m ) {
	m.map.fitBounds( L.latLngBounds( POINTS.map( function ( p ) { return [ p.y, p.x ]; } ) ), {
		paddingTopLeft: [ 24, m.restH + 24 ],
		paddingBottomRight: [ 24, 24 ],
		maxZoom: 15,
		animate: false
	} );
}

function readout( m ) {
	var outer = Math.round( m.el.getBoundingClientRect().height );
	var canvas = Math.round( m.canvas.getBoundingClientRect().height );
	m.readout.innerHTML = 'outer <b>' + outer + 'px</b> &middot; canvas <b>' + canvas +
		'px</b> &middot; band at rest <b>' + m.restH + 'px</b> &middot; open <b>' +
		m.openH + 'px</b> &middot; map covered at rest <b>' +
		Math.round( m.restH / canvas * 100 ) + '%</b>';
}

function setOpen( m, open ) {
	if ( !m.trigger ) { return; }
	m.el.toggleAttribute( 'data-open', open );
	m.trigger.setAttribute( 'aria-expanded', open ? 'true' : 'false' );
	/* Open, the summary has nothing left to say -- the facets below it are the
	   same information as controls. It becomes the close affordance. */
	var text = m.trigger.querySelector( '.cp-imap-summary__text' );
	if ( text && m.mode === 'full' ) {
		text.textContent = open ? 'Filters' : '';
		if ( !open ) { text.innerHTML = m.restLabel; }
	}
	Array.prototype.forEach.call(
		m.trigger.querySelectorAll( '.cp-imap-swatch' ),
		function ( s ) { s.hidden = open && m.mode !== 'status'; }
	);
	measure( m );
}

function build( el ) {
	var trigger = el.querySelector( '.cp-imap-summary' );
	var m = {
		el: el,
		bar: el.querySelector( '.cp-imap-bar' ),
		canvas: el.querySelector( '.cp-imap-canvas' ),
		trigger: trigger,
		mode: trigger ? trigger.getAttribute( 'data-mode' ) : null,
		readout: document.querySelector( '.readout[data-for="' + el.id + '"]' ),
		barH: -1
	};
	var textEl = trigger && trigger.querySelector( '.cp-imap-summary__text' );
	m.restLabel = textEl ? textEl.innerHTML : '';

	/* Both heights up front: the collapsed one drives the fit and the canvas
	   basis, the open one is what the readout compares it against. */
	measure( m );
	m.restH = m.barH;
	if ( trigger ) {
		setOpen( m, true );
		m.openH = m.barH;
		setOpen( m, false );
	} else {
		m.openH = m.restH;
	}
	m.el.style.setProperty( '--cp-imap-bar-h', m.restH + 'px' );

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

	if ( trigger ) {
		trigger.addEventListener( 'click', function () {
			var open = !m.el.hasAttribute( 'data-open' );
			maps.forEach( function ( o ) { if ( o !== m ) { setOpen( o, false ); } } );
			setOpen( m, open );
			/* The canvas basis follows the collapsed height, never the open one,
			   so the infobox does not change height when the band opens. */
			m.el.style.setProperty( '--cp-imap-bar-h', m.restH + 'px' );
		} );
	}

	/* A click on the map dismisses, the way any menu does. */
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

const html = '<!DOCTYPE html>\n' +
	'<html class="theme-dark skin-theme-clientpref-night">\n' +
	'<head>\n<meta charset="utf-8">\n' +
	'<meta name="viewport" content="width=device-width,initial-scale=1">\n' +
	'<title>Infobox map &mdash; collapsing the control band</title>\n' +
	'<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css">\n' +
	'<style>\n' +
	TOKENS.map( read ).join( '\n' ) + '\n' +
	read( 'Gadgets/cp-primitives/cp-primitives.css' ) + '\n' +
	read( 'Gadgets/AtlasMap/map-chrome-styles.css' ) + '\n' +
	read( 'Gadgets/AtlasMap/infobox-map-styles.css' ) + '\n' +
	PROTO + '\n' +
	HARNESS +
	'</style>\n</head>\n<body>\n' +
	'<div id="bar">' +
	'<button id="theme" class="t-facet" aria-pressed="false">Toggle theme</button>' +
	'<span class="readout">Press any trigger to open its band &mdash; it opens over ' +
	'the map, so the infobox never changes height. Escape, or a click on the map, ' +
	'closes it. Every map pans together.</span>' +
	'</div>\n' +
	'<h1>Collapsing the control band</h1>\n' +
	'<p class="note">All four sit on the settled overlay treatment, so the only ' +
	'thing changing between them is what shows before the reader asks for it.</p>\n' +
	SECTIONS.map( ( s ) =>
		'<h1>' + s.title + '</h1>\n<p class="note">' + s.note + '</p>\n' +
		'<div class="row" style="--w:' + s.w + 'px">\n' +
		VARIANTS.map( ( v ) =>
			'<div class="col"><h2>' + v.label + '</h2>\n' +
			'<p class="sub">' + v.note + '</p>\n' +
			imap( {
				id: v.key + '-' + s.w,
				kinds: s.kinds,
				collapse: v.collapse,
				mode: v.mode,
				fixed: s.fixed,
			} ) + '</div>'
		).join( '\n' ) +
		'\n</div>'
	).join( '\n' ) + '\n' +
	'<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"><\/script>\n' +
	'<script>\n' + SCRIPT + '\n<\/script>\n' +
	'</body>\n</html>\n';

fs.writeFileSync( path.join( __dirname, 'collapsed-bar.html' ), html );
process.stdout.write( 'wrote collapsed-bar.html\n' );
