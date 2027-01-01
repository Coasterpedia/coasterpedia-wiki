/*
 * Regenerates infobox-layout.html.
 *
 *     node Gadgets/AtlasMap-harness/build-infobox-layout.js
 *
 * Unlike the four bar-*.html pages, which compared proposals, this one renders
 * what SHIPPED: the real infobox-map-styles.css and map-chrome-styles.css, the
 * real infobox stylesheet that gives the narrow column its height, and the DOM
 * infobox-map-main.vue now emits, in the three cases that differ.
 *
 * It checks the things a screenshot cannot: which layout --cp-imap-fit reports,
 * that the canvas fills the narrow column rather than falling back to its 250px
 * basis, that the outer height is unchanged in the vertical layout, and that
 * the map-key toggle empties the corner without moving the map.
 *
 * The runtime below is a stand-in for infobox-map-layer.js, not a copy of it --
 * it repeats only fitPadding()'s logic, which is the part the stylesheet has to
 * agree with.
 */
'use strict';
const fs = require( 'fs' ), path = require( 'path' );
const root = path.join( __dirname, '..', '..' );
const read = ( p ) => fs.readFileSync( path.join( root, p ), 'utf8' );
const TOKENS = [ 'colors', 'typography', 'spacing', 'borders', 'fonts', 'motion', 'elevation' ]
	.map( ( n ) => 'Design/tokens/' + n + '.css' ).concat( [ 'Citizen.css' ] );

const RUNTIME = fs.readFileSync( path.join( __dirname, 'infobox-layout-runtime.js' ), 'utf8' );

const SW = { coaster: 'var(--cp-atlas-coaster)', ride: 'var(--cp-atlas-ride)', slide: 'var(--cp-atlas-slide)' };
const NAME = { coaster: 'Coasters', ride: 'Rides', slide: 'Water slides' };
const facet = ( k, n ) => '<button class="t-facet" aria-pressed="true">' +
	'<i class="cp-imap-swatch" style="background:' + SW[ k ] + '"></i>' + NAME[ k ] +
	'<span class="t-facet__count">' + n + '</span></button>';

// Exactly what infobox-map-main.vue renders now. The key replaces the facets
// INSIDE the group -- it is what a one-type scope shows instead of them -- and
// the status control is independent of it.
function imap( id, kinds, status, key ) {
	const inner = '<div class="cp-imap-facets">' +
			( key ?
				'<span class="t-chip"><i class="cp-imap-swatch" style="background:' + SW[ kinds[0][0] ] +
					'"></i>' + kinds[0][1] + ' ' + NAME[ kinds[0][0] ].toLowerCase() + '</span>' :
				kinds.map( ( k ) => facet( k[0], k[1] ) ).join( '' ) ) +
			'</div>' +
		( status ? '<div class="t-segmented cp-imap-status" role="group" aria-label="Status">' +
			'<button class="t-segmented__option" aria-pressed="true">Operating</button>' +
			'<button class="t-segmented__option" aria-pressed="false">Everything</button></div>' : '' );
	return '<div class="cp-imap" id="' + id + '"><div class="cp-imap-inner">' +
		'<div class="cp-imap-bar">' + inner + '</div>' +
		'<div class="cp-imap-canvas"></div></div></div>';
}

// The ordinary park box: a plain .infobox capped at 400px. This is the case the
// first cut missed -- it has neither --horizontal nor --column--narrow, so a
// selector keyed on those left it in the wide layout.
const sidebar = ( inner ) =>
	'<div class="infobox floatright"><div class="infobox__content">' +
	'<div class="infobox__map">' + inner + '</div></div></div>';

const narrow = ( inner ) =>
	'<div class="infobox infobox--horizontal"><div class="infobox__column infobox__column--narrow"' +
	' style="position:relative;height:320px;width:340px">' +
	'<div class="infobox__map" style="position:absolute;inset:0">' + inner + '</div></div></div>';

const CASES = [
	[ 'sidebar', 'Plain .infobox, capped at 400px &mdash; the ordinary park box', 400,
		sidebar( imap( 'sidebar', [ ['coaster',4], ['ride',1] ], true, false ) ) ],
	[ 'wide', 'Vertical layout, 720px &mdash; band along the top', 720,
		'<div style="width:720px">' + imap( 'wide', [ ['coaster',4], ['ride',1] ], true, false ) + '</div>' ],
	[ 'narrow', 'Narrow column, 340px &mdash; column down the right', 340,
		narrow( imap( 'narrow', [ ['coaster',4], ['ride',1], ['slide',2] ], true, false ) ) ],
	[ 'narrowkey', 'Narrow column, one type &mdash; the key', 340,
		narrow( imap( 'narrowkey', [ ['slide',2] ], false, true ) ) ],
	// The product-page case, and the one the old isKey got wrong: a single type
	// says nothing about whether the scope has historic rows, so the key and
	// the status control share the bar.
	[ 'narrowkeystatus', 'Narrow column, one type with historic rows &mdash; key plus toggle', 340,
		narrow( imap( 'narrowkeystatus', [ ['ride',11] ], true, true ) ) ],
	[ 'widekeystatus', 'Vertical layout, one type with historic rows', 720,
		'<div style="width:720px">' + imap( 'widekeystatus', [ ['ride',11] ], true, true ) + '</div>' ],
];

const html = '<!DOCTYPE html><html class="theme-dark skin-theme-clientpref-night"><head><meta charset="utf-8">' +
	'<meta name="viewport" content="width=device-width,initial-scale=1"><title>verify</title>' +
	'<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css"><style>' +
	TOKENS.map( read ).join( '\n' ) +
	read( 'Gadgets/cp-primitives/cp-primitives.css' ) +
	read( 'Gadgets/AtlasMap/map-chrome-styles.css' ) +
	read( 'Gadgets/AtlasMap/infobox-map-styles.css' ) +
	// The infobox's own TemplateStyles, unprefixed here. This is what gives
	// .cp-imap a definite height in the narrow column; without it the canvas
	// falls back to its 250px basis and the map does not fill the column.
	read( 'Modules/Infobox/styles.css' ) +
	'body{margin:0;padding:20px;background:var(--color-surface-0);color:var(--color-base);' +
	'font:var(--font-size-medium)/1.5 -apple-system,sans-serif}' +
	'h2{font-size:var(--font-size-small);color:var(--color-subtle);margin:24px 0 8px}' +
	'.cp-imap{border:1px solid var(--border-color-base);border-radius:var(--border-radius-medium);overflow:hidden}' +
	'.out{color:var(--color-placeholder);font-size:var(--font-size-x-small);padding-top:6px}' +
	'</style></head><body>' +
	CASES.map( ( c ) => '<h2>' + c[1] + '</h2>' + c[3] + '<div class="out" id="out-' + c[0] + '"></div>' ).join( '' ) +
	'<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"><\/script><script>' +
	RUNTIME + '<\/script></body></html>';
fs.writeFileSync( path.join( __dirname, 'infobox-layout.html' ), html );
process.stdout.write( 'wrote infobox-layout.html\n' );
