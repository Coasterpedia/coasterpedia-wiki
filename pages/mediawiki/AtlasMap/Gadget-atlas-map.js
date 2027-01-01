/*
 * atlas-map.js
 *
 * The gadget's ENTRY POINT, and the only file in the package that runs on its
 * own. A package gadget executes the first file listed in Gadgets-definition
 * and nothing else; every other file is inert until something require()s it.
 * So both maps are mounted from here — infobox-map.js sat in the package
 * unexecuted when it was left to mount itself, which is a silent failure: the
 * placeholder and its data are in the page, and nothing ever reads them.
 *
 * Each map mounts only where its own element exists, so a page carrying one
 * and not the other pays nothing for the other.
 *
 * Usage in wikitext:
 *   {{Atlas map}}              -> operating attractions
 *   {{Atlas map|status=all}}   -> every status
 *
 * data-bounds="s,w,n,e", optional, opens the map on that box instead of the
 * world. Module:CountryPage sets it for the USA.
 *
 * The infobox map has no template: Module:Maps.renderData emits its element
 * and its data together, inside the infobox.
 */
'use strict';

const Main = require( './atlas-map-main.vue' );
const infoboxMap = require( './infobox-map.js' );

document.querySelectorAll( '.cpAtlasMap' ).forEach( function ( el ) {
	Vue.createMwApp( Main, {
		status: el.dataset.status || 'operating',
		bounds: el.dataset.bounds || '',
	} ).mount( el );
} );

infoboxMap.mount();
