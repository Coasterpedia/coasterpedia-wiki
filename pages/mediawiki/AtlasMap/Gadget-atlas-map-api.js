/*
 * atlas-map-api.js
 *
 * Everything the map needs from the wiki, and the one piece it needs from a CDN.
 *
 * Data comes from Module:MapData through action=parse, because anonymous
 * readers cannot call action=cargoquery ("You don't have permission to run
 * arbitrary Cargo queries") -- the same route Module:AttractionBrowser takes.
 *
 * The two stable tiers are fetched by PAGE, not by text. action=parse&text= is
 * never parser-cached, so every visitor would pay the full parse -- 354 ms of
 * CPU for parks(). Fetching Coasterpedia:Map/data/parks by title is served from
 * the parser cache: measured 236 ms for the whole heavy cluster page against
 * 1287 ms to parse a third of it as text. Nothing is precomputed; the module
 * still runs live, the cache simply gets to do its job.
 *
 * bbox() cannot use a page -- its bounds are arbitrary -- so it stays on text=,
 * where it costs 24-70 ms.
 */
'use strict';

var api = new mw.Api();

/*
 * One cached page per (tier, status). The parser cache is per PAGE, so this map
 * is what makes the status toggle free: status=all costs 655 ms of CPU to parse
 * against 542 ms for operating, which is fine paid once on a cache miss and
 * unacceptable paid by every reader who flips the switch.
 *
 * A status with no page here still works -- it falls back to an uncached
 * text= parse -- so adding a status is a wiki page, not a deploy.
 */
var DEFAULT_STATUS = 'operating';

var TIER_PAGES = {
	operating: {
		country: 'Coasterpedia:Map/data/countries',
		park:    'Coasterpedia:Map/data/parks',
	},
	all: {
		country: 'Coasterpedia:Map/data/countries-all',
		park:    'Coasterpedia:Map/data/parks-all',
	},
};

var TIER_CALL = { country: 'countries', park: 'parks' };

/**
 * The cached page for a tier and status, or null when there isn't one.
 *
 * @param {string} tier    'country' | 'park'
 * @param {string} status
 * @return {?string}
 */
function tierPageFor( tier, status ) {
	var pages = TIER_PAGES[ status || DEFAULT_STATUS ];
	return ( pages && pages[ tier ] ) || null;
}

// Leaflet is not a ResourceLoader module here: Cargo injects it from unpkg with
// plain script tags, and only on pages that already carry a Cargo map. So the
// gadget uses whatever is present and otherwise pulls the same pinned versions
// Cargo does, keeping this the wiki's only Leaflet origin. If Leaflet is ever
// hosted on-wiki, this function is the only thing that changes.
var LEAFLET_JS  = 'https://unpkg.com/leaflet@1.9.4/dist/leaflet.js';
var LEAFLET_CSS = 'https://unpkg.com/leaflet@1.9.4/dist/leaflet.css';

var leafletPromise = null;

function ensureLeaflet() {
	if ( window.L && window.L.map ) {
		return Promise.resolve( window.L );
	}
	if ( leafletPromise ) {
		return leafletPromise;
	}
	leafletPromise = new Promise( function ( resolve, reject ) {
		if ( !document.querySelector( 'link[href="' + LEAFLET_CSS + '"]' ) ) {
			var css = document.createElement( 'link' );
			css.rel = 'stylesheet';
			css.href = LEAFLET_CSS;
			document.head.appendChild( css );
		}
		var script = document.createElement( 'script' );
		script.src = LEAFLET_JS;
		script.onload = function () {
			if ( window.L && window.L.map ) {
				resolve( window.L );
			} else {
				reject( new Error( 'Leaflet loaded but window.L is missing' ) );
			}
		};
		script.onerror = function () {
			reject( new Error( 'Could not load Leaflet from ' + LEAFLET_JS ) );
		};
		document.head.appendChild( script );
	} );
	return leafletPromise;
}

/**
 * Pull the JSON Module:MapData hides in a .cp-map-data div.
 *
 * The module wraps its payload in mw.text.nowiki, so the characters arrive as
 * HTML entities; reading textContent is what decodes them back. Do not switch
 * this to innerHTML or a regex over the markup.
 *
 * @param {string} html
 * @return {Object}
 */
function extractPayload( html ) {
	var doc = new DOMParser().parseFromString( html, 'text/html' );
	var el = doc.querySelector( '.cp-map-data' );
	if ( !el ) {
		throw new Error( 'AtlasMap: no .cp-map-data in the parse response' );
	}
	var data = JSON.parse( el.textContent.trim() );
	if ( data.error ) {
		throw new Error( 'Module:MapData: ' + data.error );
	}
	return data;
}

function parseByPage( page ) {
	return api.get( {
		action: 'parse',
		page: page,
		prop: 'text',
		disablelimitreport: 1,
		disableeditsection: 1,
		disabletoc: 1,
		formatversion: 2,
	} ).then( function ( response ) {
		return extractPayload( response.parse.text );
	} );
}

function parseByText( wikitext ) {
	return api.get( {
		action: 'parse',
		text: wikitext,
		contentmodel: 'wikitext',
		prop: 'text',
		disablelimitreport: 1,
		disableeditsection: 1,
		disabletoc: 1,
		wrapoutputclass: '',
		formatversion: 2,
	} ).then( function ( response ) {
		return extractPayload( response.parse.text );
	} );
}

/**
 * Rows for a tier, from its cached page where one exists.
 *
 * @param {string} tier    'country' | 'park'
 * @param {string} status
 * @return {Promise<Array>}
 */
function fetchTier( tier, status ) {
	var st = status || DEFAULT_STATUS;
	var page = tierPageFor( tier, st );
	var promise = page ?
		parseByPage( page ) :
		parseByText( '{{#invoke:MapData|' + TIER_CALL[ tier ] + '|status=' + st + '}}' );
	return promise.then( function ( d ) { return d.rows; } );
}

/** @return {Promise<Array>} one row per country */
function fetchCountries( status ) {
	return fetchTier( 'country', status );
}

/** @return {Promise<Array>} one row per park */
function fetchParks( status ) {
	return fetchTier( 'park', status );
}

/**
 * The individual attractions inside a bounding box.
 *
 * @param {Object} bounds  { s, n, w, e }
 * @param {Array} types    kind keys to include; empty means all
 * @param {string} status
 * @return {Promise<Array>}
 */
function fetchBbox( bounds, types, status ) {
	var call = '{{#invoke:MapData|bbox' +
		'|s=' + bounds.s + '|n=' + bounds.n +
		'|w=' + bounds.w + '|e=' + bounds.e;
	if ( types && types.length && types.length < 3 ) {
		call += '|types=' + types.join( ',' );
	}
	if ( status ) {
		call += '|status=' + status;
	}
	call += '}}';
	return parseByText( call ).then( function ( d ) { return d.rows; } );
}

module.exports = {
	DEFAULT_STATUS: DEFAULT_STATUS,
	TIER_PAGES: TIER_PAGES,
	tierPageFor: tierPageFor,
	ensureLeaflet: ensureLeaflet,
	extractPayload: extractPayload,
	fetchCountries: fetchCountries,
	fetchParks: fetchParks,
	fetchBbox: fetchBbox,
};
