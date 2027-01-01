/*
 * Regenerates bar-layout.html.
 *
 *     node Gadgets/AtlasMap-harness/build-bar-layout.js
 *
 * The page inlines, in cascade order:
 *
 *   1. Design/tokens/*.css      — a stand-in for Citizen's site-wide tokens,
 *                                 which AtlasMap now leans on entirely. These
 *                                 are a prototyping recreation and must never
 *                                 be deployed; they are here only so the map's
 *                                 colours resolve outside the wiki.
 *   2. cp-primitives.css        — the real primitives gadget, unmodified. The
 *                                 control row is .t-facet and .t-segmented.
 *   3. map-chrome-styles.css    — the real shared stylesheet, which is where
 *                                 the type palette now lives.
 *   4. atlas-map-styles.css     — Coasterpedia:Map's own.
 *   5. infobox-map-styles.css   — the infobox map's own.
 *
 * The markup below is atlas-map-main.vue's and infobox-map-main.vue's templates
 * with the directives resolved by hand; keep them in step when either changes.
 *
 * The infobox samples are at the widths that actually occur: 340px is
 * .infobox__column--narrow, where the band has to wrap, and 720px is the
 * vertical layout just before the infobox collapses.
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
	// The wiki's own overrides on top of them -- Citizen.css is where
	// --background-color-progressive-subtle and the pure-white light surfaces
	// actually come from, and the primitives depend on both.
	'Citizen.css',
];

const KINDS = [
	{ key: 'coaster', plural: 'Coasters', n: 274 },
	{ key: 'ride', plural: 'Rides', n: 730 },
	{ key: 'slide', plural: 'Water slides', n: 223 },
];

function facet( k, on ) {
	return '<button class="t-facet" aria-pressed="' + ( on ? 'true' : 'false' ) + '">' +
		'<i class="cp-atlas-swatch" style="background:var(--cp-atlas-' + k.key + ')"></i>' +
		k.plural +
		( on ? '<span class="t-facet__count">' + k.n.toLocaleString( 'en-GB' ) + '</span>' : '' ) +
		'</button>';
}

function map( opts ) {
	const kinds = KINDS.map( ( k ) => ( { k: k, on: opts.off !== k.key } ) );
	const shown = kinds.filter( ( x ) => x.on );
	const total = shown.reduce( ( s, x ) => s + x.k.n, 0 );

	return '<div class="cp-atlas">\n' +
		'\t<div class="cp-atlas-bar-row">\n\t\t' +
		kinds.map( ( x ) => facet( x.k, x.on ) ).join( '' ) +
		'\n\t\t<div class="cp-atlas-spacer"></div>\n' +
		'\t\t<div class="t-segmented" role="group" aria-label="Status">' +
		'<button class="t-segmented__option" aria-pressed="true">Operating</button>' +
		'<button class="t-segmented__option" aria-pressed="false">Everything</button>' +
		'</div>\n\t</div>\n' +
		'\t<div class="cp-atlas-stats-row">\n' +
		// With a type filtered out, onState() nulls grandTotal -- "497 of 2,074"
		// would compare two different questions -- so the readout drops the "of".
		'\t\t<div class="cp-atlas-readout"><b>' + total.toLocaleString( 'en-GB' ) + '</b>' +
		( opts.off ? '' : ' of 2,074' ) + ' attractions mapped</div>\n' +
		'\t\t<div class="cp-atlas-composition"><div class="cp-atlas-bar lg">' +
		shown.map( ( x ) =>
			'<i style="background:var(--cp-atlas-' + x.k.key + ');flex:' + x.k.n + '"></i>'
		).join( '' ) +
		'</div></div>\n\t</div>\n' +
		( opts.error ?
			'\t<div class="cp-atlas-error">' + opts.error + '</div>\n' : '' ) +
		'\t<div class="cp-atlas-canvas"></div>\n' +
		'</div>';
}

// ── the infobox map ────────────────────────────────────────────────────────

const IKINDS = {
	coaster: { plural: 'Coasters', swatch: 'var(--cp-atlas-coaster)' },
	ride: { plural: 'Rides', swatch: 'var(--cp-atlas-ride)' },
	slide: { plural: 'Water slides', swatch: 'var(--cp-atlas-slide)' },
	park: { plural: 'Parks', swatch: 'var(--color-progressive)' },
};

function ifacet( key, n, on ) {
	const k = IKINDS[ key ];
	return '<button class="t-facet" aria-pressed="' + ( on ? 'true' : 'false' ) + '">' +
		'<i class="cp-imap-swatch" style="background:' + k.swatch + '"></i>' +
		k.plural + '<span class="t-facet__count">' + n + '</span></button>';
}

/**
 * @param {Object} opts  kinds: [ [key, count, on] ]; status: show the toggle;
 *                       empty: the filter has emptied the map
 */
function imap( opts ) {
	const bar = opts.kinds.length > 1 || opts.status;
	return '<div class="cp-imap">\n\t<div class="cp-imap-inner">\n' +
		( bar ?
			'\t\t<div class="cp-imap-bar">' +
				'<div class="cp-imap-facets">' +
				opts.kinds.map( ( k ) => ifacet( k[ 0 ], k[ 1 ], k[ 2 ] !== false ) ).join( '' ) +
				'</div>' +
				( opts.status ?
					'<div class="t-segmented cp-imap-status" role="group" aria-label="Status">' +
					'<button class="t-segmented__option" aria-pressed="true">Operating</button>' +
					'<button class="t-segmented__option" aria-pressed="false">Everything</button>' +
					'</div>' : '' ) +
				'</div>\n' : '' ) +
		'\t\t<div class="cp-imap-canvas"></div>\n' +
		( opts.empty ?
			'\t\t<div class="cp-imap-empty">Nothing to show with these filters.</div>\n' : '' ) +
		'\t</div>\n</div>';
}

const ISAMPLES = [
	{
		title: 'Park &mdash; narrow map column, 340px',
		w: 340,
		opts: { kinds: [ [ 'coaster', 18 ], [ 'ride', 47 ], [ 'slide', 9 ] ], status: true },
	},
	{
		title: 'Park company &mdash; parks and travelling attractions',
		w: 340,
		opts: { kinds: [ [ 'coaster', 6 ], [ 'ride', 11 ], [ 'park', 23 ] ], status: true },
	},
	{
		title: 'Manufacturer &mdash; vertical layout, 720px',
		w: 720,
		opts: { kinds: [ [ 'coaster', 412 ], [ 'ride', 88 ], [ 'slide', 3 ] ], status: true },
	},
	{
		title: 'A type switched off &mdash; the count stays, the swatch dims',
		w: 340,
		opts: { kinds: [ [ 'coaster', 18 ], [ 'ride', 47, false ], [ 'slide', 9 ] ], status: true },
	},
	{
		title: 'Filtered to nothing',
		w: 340,
		opts: { kinds: [ [ 'coaster', 0 ], [ 'ride', 0 ], [ 'slide', 0 ] ], status: true, empty: true },
	},
	{
		title: 'One type, all operating &mdash; no band at all',
		w: 340,
		opts: { kinds: [ [ 'coaster', 9 ] ] },
	},
];

const SAMPLES = [
	{ title: 'Desktop &mdash; 1900px', w: 1900, opts: {} },
	{ title: 'Tablet &mdash; 900px', w: 900, opts: {} },
	{ title: 'Mobile &mdash; 390px', w: 390, opts: {} },
	{ title: 'One type off &mdash; the chip drops its count', w: 900, opts: { off: 'ride' } },
	{ title: 'Error', w: 900, opts: { error: 'Map data unavailable (HTTP 500)' } },
];

const html = '<!DOCTYPE html>\n' +
	'<html class="theme-dark skin-theme-clientpref-night">\n' +
	'<head>\n<meta charset="utf-8">\n' +
	// Without this a mobile emulator lays out at its 980px default and the
	// max-width: 720px query never fires, so the "mobile" sample silently
	// shows desktop CSS.
	'<meta name="viewport" content="width=device-width,initial-scale=1">\n' +
	'<title>AtlasMap bar layout</title>\n' +
	'<style>\n' +
	TOKENS.map( read ).join( '\n' ) + '\n' +
	read( 'Gadgets/cp-primitives/cp-primitives.css' ) + '\n' +
	read( 'Gadgets/AtlasMap/map-chrome-styles.css' ) + '\n' +
	read( 'Gadgets/AtlasMap/atlas-map-styles.css' ) + '\n' +
	read( 'Gadgets/AtlasMap/infobox-map-styles.css' ) + '\n' +
	// Harness chrome only. Nothing below ships.
	'body{margin:0;padding:20px;background:var(--color-surface-0);' +
	'font:var(--font-size-medium)/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}\n' +
	'.wrap{max-width:var(--w,1900px);margin:0 auto}\n' +
	'h2{color:var(--color-subtle);font-size:var(--font-size-small);' +
	'font-weight:500;margin:26px 0 8px}\n' +
	// The canvas is a real map on the wiki; here it is just a band of ground.
	'.cp-atlas-canvas{height:44px!important}\n' +
	'.cp-imap-canvas{height:44px!important;flex:none}\n' +
	// The infobox draws the frame around the map on the wiki; here it is drawn
	// so the samples do not float on the page ground.
	'.cp-imap{border:1px solid var(--border-color-base);' +
	'border-radius:var(--border-radius-medium);overflow:hidden}\n' +
	'h1{color:var(--color-emphasized);font-size:var(--font-size-large);' +
	'margin:40px 0 0;padding-top:20px;border-top:1px solid var(--border-color-base)}\n' +
	'#theme{position:fixed;top:10px;right:10px;z-index:9}\n' +
	'</style>\n</head>\n<body>\n' +
	'<button id="theme" class="t-segmented__option">Toggle theme</button>\n' +
	'<div class="wrap"><h1>Coasterpedia:Map</h1></div>\n' +
	SAMPLES.map( ( s ) =>
		'<div class="wrap" style="--w:' + s.w + 'px"><h2>' + s.title + '</h2>\n' +
		map( s.opts ) + '</div>'
	).join( '\n' ) + '\n' +
	'<div class="wrap"><h1>Infobox map</h1></div>\n' +
	ISAMPLES.map( ( s ) =>
		'<div class="wrap" style="--w:' + s.w + 'px"><h2>' + s.title + '</h2>\n' +
		imap( s.opts ) + '</div>'
	).join( '\n' ) + '\n' +
	'<script>document.getElementById("theme").onclick=function(){' +
	'document.documentElement.classList.toggle("theme-dark");' +
	'document.documentElement.classList.toggle("skin-theme-clientpref-night");' +
	'};<\/script>\n' +
	'</body>\n</html>\n';

fs.writeFileSync( path.join( __dirname, 'bar-layout.html' ), html );
process.stdout.write( 'wrote bar-layout.html\n' );
