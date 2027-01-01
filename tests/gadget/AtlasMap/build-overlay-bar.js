/*
 * Regenerates overlay-bar.html.
 *
 *     node Gadgets/AtlasMap-harness/build-overlay-bar.js
 *
 * bar-layout.html answers "does the control band wrap correctly"; its canvas is
 * a 44px band of flat ground. This page answers the question that one cannot:
 * if the band is lifted ON TO the map, is it still legible over real tiles?
 *
 * So the maps here are live Leaflet with the gadget's own basemaps, and every
 * sample is pannable -- sliding a pale road or a dark park polygon under the
 * band is the whole test. Zooming out past z15 swaps OSM detail for the Esri
 * canvas pair exactly as map-chrome.js does, so both tilesets get judged.
 *
 * Five variants, at the two widths that actually occur:
 *
 *   A  anchored     today's build -- band above the map, in flow
 *   B  frost 82%    overlaid, tinted to the same 82% the attribution uses
 *   C  frost 92%    overlaid, nearly opaque
 *   D  bare         overlaid, no band at all; the chips' own surfaces carry it
 *   E  bare/on-image  as D, with the controls inverted the way .t-segmented--on-image
 *                     already is over photography
 *
 * The prototype CSS is in PROTO below, kept in the shape it would take in
 * infobox-map-styles.css so an approved variant lifts straight across. Nothing
 * else on this page ships.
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
   Everything below is the candidate addition to infobox-map-styles.css. The
   variant is chosen per-sample with data-variant on .cp-imap; if one is
   adopted, data-bar="over" becomes unconditional and the variant attribute
   disappears along with the four it did not win.

   Shared by every overlaid variant. The band leaves the flow and the canvas
   takes the whole box, so the map gains exactly the area the band used to
   occupy -- and the container's outer height is unchanged, which is what makes
   this cost nothing on the page. */

.cp-imap[ data-bar='over' ] .cp-imap-inner {
	position: relative;
}

.cp-imap[ data-bar='over' ] .cp-imap-bar {
	position: absolute;
	inset: 0 0 auto;
	/* Over Leaflet's control corners, which sit at 1000. */
	z-index: 1001;
}

/* No divider: the band sits ON the map now, and the infobox's own section
   border above is what separates the map from the fields.

   The basis carries the band's height so an auto-height parent -- the vertical
   infobox layout -- ends up exactly as tall as it was when the band was in
   flow. Where the parent has a definite height (the narrow map column,
   fullscreen) the calc is inert and the map simply gains the band's area. */
.cp-imap[ data-bar='over' ] .cp-imap-canvas {
	border-top: 0;
	flex: 1 1 calc( 250px + var( --cp-imap-bar-h, 0px ) );
}

/* Zoom sits top-left and fullscreen top-right, so a full-width band lands on
   both. Two classes beats .leaflet-top's one, which is what keeps this from
   losing on source order to the leaflet.css ensureLeaflet() appends after the
   gadget stylesheet. */
.cp-imap[ data-bar='over' ] .leaflet-top {
	top: var( --cp-imap-bar-h, 0px );
}

/* The empty state was a flow item under the canvas; overlaid there is no
   "under", so it centres on the map. */
.cp-imap[ data-bar='over' ] .cp-imap-empty {
	position: absolute;
	left: 50%;
	top: calc( 50% + var( --cp-imap-bar-h, 0px ) / 2 );
	transform: translate( -50%, -50% );
	z-index: 1000;
	background: color-mix( in srgb, var( --color-surface-0 ) 88%, transparent );
	border-radius: var( --border-radius-medium );
}

/* ── B / C — frosted ──────────────────────────────────────────────────────
   The tint is what has to carry the text contrast, not the blur: blur moves
   the ground around without setting a floor under it. 82% is the number the
   attribution already uses over these same tiles. */

.cp-imap[ data-variant='frost82' ] .cp-imap-bar {
	background: color-mix( in srgb, var( --color-surface-0 ) 82%, transparent );
	backdrop-filter: var( --backdrop-filter-frosted-glass );
	-webkit-backdrop-filter: var( --backdrop-filter-frosted-glass );
}

.cp-imap[ data-variant='frost92' ] .cp-imap-bar {
	background: color-mix( in srgb, var( --color-surface-0 ) 92%, transparent );
	backdrop-filter: var( --backdrop-filter-frosted-glass );
	-webkit-backdrop-filter: var( --backdrop-filter-frosted-glass );
}

/* A dropped backdrop-filter fails silently to a transparent band, so the flat
   fallback is not optional. prefers-reduced-transparency, not -motion. */
@media ( prefers-reduced-transparency: reduce ) {
	.cp-imap[ data-variant='frost82' ] .cp-imap-bar,
	.cp-imap[ data-variant='frost92' ] .cp-imap-bar {
		backdrop-filter: none;
		-webkit-backdrop-filter: none;
		background: var( --color-surface-0 );
	}
}

@supports not ( ( backdrop-filter: blur( 1px ) ) or ( -webkit-backdrop-filter: blur( 1px ) ) ) {
	.cp-imap[ data-variant='frost82' ] .cp-imap-bar,
	.cp-imap[ data-variant='frost92' ] .cp-imap-bar {
		background: var( --color-surface-0 );
	}
}

/* ── D — bare ─────────────────────────────────────────────────────────────
   No band. .t-facet is --color-surface-1 and .t-segmented --color-surface-2,
   both opaque, so the TEXT is legible by construction. What is on trial is
   whether the controls still read as objects: their borders are
   --border-color-base, a low-contrast grey chosen against a page ground, not
   against arbitrary tiles. */

.cp-imap[ data-variant='bare' ] .cp-imap-bar {
	background: none;
}

/* ── E — bare, inverted ───────────────────────────────────────────────────
   .t-segmented--on-image exists for exactly this ("over a photo or a map a
   tinted outline cannot read, so selection inverts"); .t-facet has no such
   modifier, so the facets are scoped to this surface rather than the bare
   class being redefined. If E wins, that scoped block is the argument for
   adding --on-image to .t-facet in the primitives instead. */

.cp-imap[ data-variant='bare-oni' ] .cp-imap-bar {
	background: none;
}

.cp-imap[ data-variant='bare-oni' ] .t-facet {
	border-color: rgba( 255, 255, 255, 0.18 );
	background-color: rgba( 0, 0, 0, 0.68 );
	color: rgba( 255, 255, 255, 0.72 );
}

.cp-imap[ data-variant='bare-oni' ] .t-facet[ aria-pressed='true' ] {
	background-color: #fff;
	border-color: #fff;
	color: #14160f;
}

.cp-imap[ data-variant='bare-oni' ] .t-segmented {
	border-color: rgba( 255, 255, 255, 0.18 );
	background-color: rgba( 0, 0, 0, 0.68 );
}

.cp-imap[ data-variant='bare-oni' ] .t-segmented__option {
	color: rgba( 255, 255, 255, 0.72 );
}

.cp-imap[ data-variant='bare-oni' ] .t-segmented__option[ aria-pressed='true' ] {
	background-color: #fff;
	box-shadow: none;
	color: #14160f;
}
/* ══ end prototype ═════════════════════════════════════════════════════════ */
`;

// ── markup ─────────────────────────────────────────────────────────────────

const IKINDS = {
	coaster: { plural: 'Coasters', swatch: 'var(--cp-atlas-coaster)' },
	ride: { plural: 'Rides', swatch: 'var(--cp-atlas-ride)' },
	slide: { plural: 'Water slides', swatch: 'var(--cp-atlas-slide)' },
};

function ifacet( key, n, on ) {
	const k = IKINDS[ key ];
	return '<button class="t-facet" aria-pressed="' + ( on ? 'true' : 'false' ) + '">' +
		'<i class="cp-imap-swatch" style="background:' + k.swatch + '"></i>' +
		k.plural + '<span class="t-facet__count">' + n + '</span></button>';
}

/**
 * One sample map.
 *
 * @param {Object} o  id; kinds: [ [key, count] ]; over: overlay the band;
 *                    variant: the data-variant value; fixed: mimic the narrow
 *                    column's definite height
 * @return {string}
 */
function imap( o ) {
	return '<div class="frame' + ( o.fixed ? ' frame--fixed' : '' ) + '">\n' +
		'<div class="cp-imap" id="' + o.id + '"' +
		( o.over ? ' data-bar="over"' : '' ) +
		( o.variant ? ' data-variant="' + o.variant + '"' : '' ) + '>\n' +
		'\t<div class="cp-imap-inner">\n' +
		'\t\t<div class="cp-imap-bar">' +
			'<div class="cp-imap-facets">' +
			o.kinds.map( ( k ) => ifacet( k[ 0 ], k[ 1 ], k[ 2 ] !== false ) ).join( '' ) +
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
	{ key: 'anchored', label: 'A &mdash; anchored (today)', over: false, variant: null },
	{ key: 'frost82', label: 'B &mdash; frosted, 82% tint', over: true, variant: 'frost82' },
	{ key: 'frost92', label: 'C &mdash; frosted, 92% tint', over: true, variant: 'frost92' },
	{ key: 'bare', label: 'D &mdash; bare, no band', over: true, variant: 'bare' },
	{ key: 'bare-oni', label: 'E &mdash; bare, controls inverted', over: true, variant: 'bare-oni' },
];

// A park: three coasters and a ride in one corner of Århus, plus a fourth
// coaster further out so the fit has something to frame. Synthetic positions --
// this page is about the band, not about Tivoli Friheden's actual layout.
const POINTS = [
	{ t: 'coaster', y: 56.14710, x: 10.19280, n: 'Coaster A', h: false },
	{ t: 'coaster', y: 56.14650, x: 10.19410, n: 'Coaster B', h: false },
	{ t: 'coaster', y: 56.14620, x: 10.19440, n: 'Coaster C', h: false },
	{ t: 'coaster', y: 56.14580, x: 10.19320, n: 'Coaster D', h: true },
	{ t: 'ride', y: 56.14752, x: 10.19248, n: 'Ride A', h: false },
];

const KINDS_340 = [ [ 'coaster', 4 ], [ 'ride', 1 ], [ 'slide', 2 ] ];
const KINDS_720 = [ [ 'coaster', 4 ], [ 'ride', 1 ] ];

const SECTIONS = [
	{
		w: 340,
		title: 'Narrow map column &mdash; 340px, definite height',
		note: 'The band wraps to two lines here, and to three once a water slide ' +
			'facet is present. The frame is a fixed 320px, the way ' +
			'<code>.infobox__map { inset: 0 }</code> gives it one on the wiki: ' +
			'A gets a 320px box minus its band, every overlay gets the whole 320.',
		kinds: KINDS_340,
		fixed: true,
	},
	{
		w: 720,
		title: 'Vertical layout &mdash; 720px, auto height',
		note: 'Nothing constrains the height here, so the readout under each map is ' +
			'the claim being checked: the overlaid outer height should match A&rsquo;s, ' +
			'and the uncovered map area should match A&rsquo;s canvas.',
		kinds: KINDS_720,
		fixed: false,
	},
];

// ── harness chrome ─────────────────────────────────────────────────────────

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
	color: var( --color-subtle );
	font-size: var( --font-size-small );
	font-weight: 500;
	margin: 22px 0 8px;
}

p.note {
	color: var( --color-subtle );
	font-size: var( --font-size-small );
	max-width: 62ch;
	margin: 4px 0 0;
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

.frame {
	width: var( --w, 340px );
	max-width: 100%;
}

/* The infobox draws this on the wiki; here it keeps the samples off the page
   ground. overflow:hidden also proves the overlaid band respects the radius. */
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
	position: sticky;
	top: 0;
	z-index: 20;
	display: flex;
	gap: 8px;
	align-items: center;
	flex-wrap: wrap;
	padding: 8px 0 12px;
	background: var( --color-surface-0 );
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
var COLORS = {};
var maps = [];

function prefersDark() {
	return document.documentElement.classList.contains( 'skin-theme-clientpref-night' );
}

function cssVar( el, name, fallback ) {
	var v = getComputedStyle( el ).getPropertyValue( name );
	return ( v && v.trim() ) || fallback;
}

/* map-chrome.js's applyTiles(), trimmed to what this page needs. The swap at
   z15 matters: a park map opens on OSM detail, so that busy ground is what the
   band actually has to survive -- the quiet Esri canvas only appears once the
   reader zooms out. */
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
	var root = m.el;
	COLORS = {
		coaster: cssVar( root, '--cp-atlas-coaster', '#e73235' ),
		ride: cssVar( root, '--cp-atlas-ride', '#f38f1a' ),
		slide: cssVar( root, '--cp-atlas-slide', '#3b6db4' ),
		ground: cssVar( root, '--color-surface-0', '#fff' )
	};
	m.marks.clearLayers();
	POINTS.forEach( function ( p ) {
		var c = COLORS[ p.t ];
		m.marks.addLayer( L.circleMarker( [ p.y, p.x ], {
			radius: p.h ? 4.5 : 5,
			weight: 2,
			color: p.h ? c : COLORS.ground,
			fillColor: p.h ? COLORS.ground : c,
			fillOpacity: 1
		} ).bindTooltip( p.n, { className: 'cp-map-tip', sticky: true } ) );
	} );
}

/* The band's height is measured, never assumed -- it wraps to one, two or three
   lines depending on width and on how many facets the scope has. Everything
   downstream (the canvas basis, the Leaflet control offset, the fit padding)
   reads it off this property. */
function measure( m ) {
	var h = m.bar ? m.bar.offsetHeight : 0;
	if ( h === m.barH ) { return false; }
	m.barH = h;
	m.el.style.setProperty( '--cp-imap-bar-h', h + 'px' );
	return true;
}

/* fitBounds with a bigger top padding, rather than a computed centre: the
   points frame into the UNCOVERED rectangle by construction, and stay framed
   when the scope changes shape or the band rewraps. */
function fit( m ) {
	var top = ( m.over ? m.barH : 0 ) + 24;
	m.map.fitBounds( L.latLngBounds( POINTS.map( function ( p ) { return [ p.y, p.x ]; } ) ), {
		paddingTopLeft: [ 24, top ],
		paddingBottomRight: [ 24, 24 ],
		maxZoom: 15,
		animate: false
	} );
}

function readout( m ) {
	var outer = Math.round( m.el.getBoundingClientRect().height );
	var canvas = Math.round( m.canvas.getBoundingClientRect().height );
	var free = m.over ? canvas - m.barH : canvas;
	m.readout.innerHTML = 'outer <b>' + outer + 'px</b> &middot; canvas <b>' +
		canvas + 'px</b> &middot; uncovered <b>' + free + 'px</b> &middot; band <b>' +
		m.barH + 'px</b>';
}

function build( el ) {
	var m = {
		el: el,
		over: el.getAttribute( 'data-bar' ) === 'over',
		bar: el.querySelector( '.cp-imap-bar' ),
		canvas: el.querySelector( '.cp-imap-canvas' ),
		readout: document.querySelector( '.readout[data-for="' + el.id + '"]' ),
		barH: -1
	};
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

	/* The ResizeObserver the gadget does not currently have. It is what keeps a
	   rewrapped band from leaving the fit padding stale -- and it would also
	   rescue a map whose container gets its size late inside a collapsed
	   section, which nothing does today. */
	if ( window.ResizeObserver ) {
		new ResizeObserver( function () {
			if ( measure( m ) ) { fit( m ); }
			m.map.invalidateSize();
			readout( m );
		} ).observe( m.bar );
	}

	maps.push( m );
}

Array.prototype.forEach.call( document.querySelectorAll( '.cp-imap' ), build );

document.getElementById( 'theme' ).onclick = function () {
	document.documentElement.classList.toggle( 'theme-dark' );
	document.documentElement.classList.toggle( 'skin-theme-clientpref-night' );
	maps.forEach( function ( m ) {
		m.tileKey = null;
		applyTiles( m );
		draw( m );
	} );
};

/* Every sample pans together, so a patch of ground can be dragged under all
   five bands at once and compared on the same tiles.

   On moveend, never move: ten synced maps re-tiling on every frame of a drag
   locks the page up. Once per gesture is all this needs. */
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
	'<title>Infobox map &mdash; control band over the map</title>\n' +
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
	'<span class="readout">Every map pans together. Drag a pale road, then a dark ' +
	'park polygon, under the bands &mdash; that is the test. Zoom out past z15 to ' +
	'swap OSM detail for the Esri canvas pair.</span>' +
	'</div>\n' +
	'<h1>Infobox map &mdash; control band over the map</h1>\n' +
	'<p class="note">Five treatments of the same band, on live tiles. A is what is ' +
	'built today; B&ndash;E lift the band on to the map and grow the canvas by its ' +
	'height, so the uncovered map area and the outer height both stay where they ' +
	'were.</p>\n' +
	SECTIONS.map( ( s ) =>
		'<h1>' + s.title + '</h1>\n<p class="note">' + s.note + '</p>\n' +
		'<div class="row" style="--w:' + s.w + 'px">\n' +
		VARIANTS.map( ( v ) =>
			'<div><h2>' + v.label + '</h2>\n' +
			imap( {
				id: v.key + '-' + s.w,
				kinds: s.kinds,
				over: v.over,
				variant: v.variant,
				fixed: s.fixed,
			} ) + '</div>'
		).join( '\n' ) +
		'\n</div>'
	).join( '\n' ) + '\n' +
	'<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"><\/script>\n' +
	'<script>\n' + SCRIPT + '\n<\/script>\n' +
	'</body>\n</html>\n';

fs.writeFileSync( path.join( __dirname, 'overlay-bar.html' ), html );
process.stdout.write( 'wrote overlay-bar.html\n' );
