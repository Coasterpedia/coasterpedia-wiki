/**
 * attraction-browser.js
 *
 * Entry point. Mounts one AttractionBrowser instance per .attractionBrowser
 * element on the page, passing the config name from the data-config attribute.
 * Using a class rather than an id allows multiple browsers on one page.
 *
 * Usage in wikitext:
 *   {{AttractionBrowser}}               → mounts with config_name=coasters (default)
 *   {{AttractionBrowser|waterslides}}   → mounts with config_name=waterslides
 */

const Main = require( './attraction-browser-main.vue' );

document.querySelectorAll( '.attractionBrowser' ).forEach( function ( el ) {
	const configName = el.dataset.config || 'coasters';
	// Template:AttractionBrowser renders the config into the page, which saves
	// the first round trip. A page parsed before the template did so has none,
	// and the component fetches it as it always did.
	let initialConfig = null;
	const dataEl = el.querySelector( '.ab-data' );
	if ( dataEl ) {
		try {
			initialConfig = JSON.parse( dataEl.textContent ).config || null;
		} catch ( e ) {}
	}
	Vue.createMwApp( Main, { configName: configName, initialConfig: initialConfig } ).mount( el );
} );
