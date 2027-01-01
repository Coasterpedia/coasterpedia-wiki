/**
 * attraction-browser-api.js
 *
 * Handles all communication with Module:AttractionBrowser via action=parse.
 * The Lua module wraps its JSON output in <div class="ab-data">, which we
 * extract here before parsing.
 *
 * Config is loaded by name via fetchConfig() on startup rather than passed
 * inline, avoiding MediaWiki's template argument length limit.  The resolved
 * config object is then passed to all subsequent API calls and held in
 * memory for the session.
 */

const api = new mw.Api();

/**
 * Call a Module:AttractionBrowser function with the given parameters.
 * Returns a Promise resolving to the parsed JSON object.
 *
 * @param {string} func   - Lua function name: 'query', 'options', or 'getConfig'
 * @param {Object} params - Key/value pairs passed as template args
 * @returns {Promise<Object>}
 */
function callModule( func, params ) {
	let invoke = '{{#invoke:AttractionBrowser|' + func;
	for ( const [ key, val ] of Object.entries( params ) ) {
		if ( val !== null && val !== undefined && val !== '' ) {
			invoke += '|' + key + '=' + val;
		}
	}
	invoke += '}}';

	return api.get( {
		action:             'parse',
		text:               invoke,
		contentmodel:       'wikitext',
		prop:               'text',
		disablelimitreport: true,
		disableeditsection: true,
		disabletoc:         true,
		wrapoutputclass:    '',
		smaxage:            0,
		maxage:             0,
	} ).then( function ( response ) {
		const html   = response.parse.text[ '*' ];
		const doc    = new DOMParser().parseFromString( html, 'text/html' );
		const dataEl = doc.querySelector( '.ab-data' );
		if ( !dataEl ) {
			throw new Error( 'AttractionBrowser: no data div found in parse response' );
		}
		const json = dataEl.textContent.trim();
		const data = JSON.parse( json );
		if ( data.error ) {
			throw new Error( 'Lua error: ' + data.error );
		}
		return data;
	} );
}

/**
 * Fetch the named config from the Lua registry.
 * Called once on mount; the resolved config is then passed to all subsequent
 * fetchOptions / fetchResults calls.
 *
 * @param {string} configName - Key in Module:AttractionBrowser's CONFIG_REGISTRY
 * @returns {Promise<Object>} - The full config object
 */
function fetchConfig( configName ) {
	return callModule( 'getConfig', { config_name: configName } )
		.then( function ( data ) {
			return data.config;
		} );
}

/**
 * Every list filter in the config, including the three inside a product block.
 *
 * A product block is one control in the sidebar but three ordinary list filters
 * underneath -- manufacturer, product, product_variant -- on the arg keys they
 * had when they were three separate config entries. Anything walking the config
 * for list filters has to see through the block, or those three stop reaching
 * the module: the sidebar goes on ticking boxes and drawing chips while the
 * query ignores them entirely. Mirrors filtersOfType in Module:AttractionBrowser.
 *
 * @param {Object} config
 * @returns {Array}
 */
function listFiltersOf( config ) {
	const out = [];
	for ( const f of ( config.filters || [] ) ) {
		if ( f.type === 'list' ) out.push( f );
		if ( f.subFilters ) {
			for ( const sub of f.subFilters ) {
				if ( sub.type === 'list' ) out.push( sub );
			}
		}
	}
	return out;
}

/**
 * @param {Object} f
 * @returns {string}
 */
function listKey( f ) {
	return f.argKey || f.columns[ 0 ].toLowerCase();
}

/**
 * Build filter params from the current filter state.
 * Range and list filter arg keys are derived from the resolved config so they
 * stay in sync with the Lua module's expectations.
 *
 * @param {Object} filters - Reactive filter state from main.vue
 * @param {Object} config  - The resolved config object
 * @returns {Object}
 */
function buildFilterParams( filters, config ) {
	const params = {};

	if ( filters.status && filters.status.size > 0 ) {
		params.status = [ ...filters.status ].join( ',' );
	}
	if ( filters.countries.length ) {
		params.country = filters.countries.join( ',' );
	}
	if ( filters.states && filters.states.length ) {
		params.state = filters.states.join( ',' );
	}
	if ( filters.locationFilter && filters.locationFilter !== 'both' ) {
		params.location_filter = filters.locationFilter;
	}
	if ( filters.travelling ) {
		params.travelling = 1;
	}
	if ( filters.moved ) {
		params.moved = filters.moved;
	}
	if ( filters.photo ) {
		params.photo = filters.photo;
	}
	if ( filters.nameSearch ) {
		params.q = filters.nameSearch;
		// Only alongside a query: the scope is a question about the search, and
		// with the box empty there is no search for it to narrow.
		if ( filters.searchScope && filters.searchScope !== 'both' ) {
			params.q_scope = filters.searchScope;
		}
	}

	// List filters — keyed by argKey or lowercase of first column name
	for ( const f of listFiltersOf( config ) ) {
		const key    = listKey( f );
		const values = filters.listFilters && filters.listFilters[ key ];
		if ( values && values.length ) {
			params[ key ] = values.join( ',' );
		}
		// History sub-filter mode — only send when not the default 'both'
		if ( f.historyType && filters.historyModes ) {
			const hmode = filters.historyModes[ key ];
			if ( hmode && hmode !== 'both' ) {
				params[ key + '_history' ] = hmode;
			}
		}
	}

	// Range filters — keyed by lowercase column name
	for ( const f of ( config.filters || [] ) ) {
		if ( f.type !== 'range' ) continue;
		const key   = f.column.toLowerCase();
		const range = filters.rangeFilters && filters.rangeFilters[ key ];
		if ( range ) {
			if ( range.min !== null ) params[ key + '_min' ] = range.min;
			if ( range.max !== null ) params[ key + '_max' ] = range.max;
		}
	}

	return params;
}

/**
 * Fetch filter option lists with faceted counts.
 *
 * @param {string} configName - Named config key (e.g. 'coasters')
 * @param {Object} config     - The resolved config object (sent as JSON to avoid submodule require)
 * @param {Object} [filters]  - Current filter state (omit on first unfiltered load)
 * @returns {Promise<Object>}
 */
function fetchOptions( configName, config, filters ) {
	const params = Object.assign(
		{ config_name: configName },
		filters ? buildFilterParams( filters, config ) : {}
	);
	return callModule( 'options', params );
}

/**
 * Fetch a page of results.
 *
 * @param {string} configName - Named config key
 * @param {Object} config     - The resolved config object
 * @param {Object} filters    - Current filter state
 * @param {string} sort       - Sort field key (lowercase column name or 'name')
 * @param {string} dir        - 'asc' or 'desc'
 * @param {number} limit      - Page size
 * @param {number} offset     - Pagination offset
 * @param {Object} [extra]    - More args, e.g. { grand_total: 1 } on first load
 * @returns {Promise<{total: number, results: Array, grandTotal?: number}>}
 */
function fetchResults( configName, config, filters, sort, dir, limit, offset, extra ) {
	const params = Object.assign(
		buildFilterParams( filters, config ),
		{
			config_name: configName,
			limit:       limit,
			offset:      offset,
			sort:        sort,
			dir:         dir,
		},
		extra || {}
	);
	return callModule( 'query', params );
}

/**
 * A row's photo as a 330px thumbnail URL, or null for no photo.
 *
 * SVGs return null (no thumb available without index.php), so the list's
 * placeholder SVG reads as no photo. The row and the photo card ask for the same
 * width, so switching view reuses thumbnails the wiki has already made.
 *
 * Keep the width on $wgThumbnailSteps: off-step files were deleted from R2, and
 * thumb.php 500s on one the wiki still believes exists (Dec 2026).
 *
 * @param {string|null} image - 'File:X.jpg' or 'X.jpg'
 * @returns {string|null}
 */
function thumbUrlFor( image ) {
	if ( !image ) return null;
	const fn = image.replace( /^File:/i, '' );
	if ( /\.svg$/i.test( fn ) ) return null;
	const encoded = encodeURIComponent( fn.replace( / /g, '_' ) ).replace( /%2F/g, '/' );
	return mw.config.get( 'wgScriptPath' ) + '/thumb.php?f=' + encoded + '&w=330';
}

module.exports = {
	fetchConfig, fetchOptions, fetchResults, thumbUrlFor,
	listFiltersOf, listKey,
	// Exported for the offline suite: buildFilterParams is where a config walk
	// that cannot see product sub-filters shows up as "the filter does nothing".
	buildFilterParams,
};
