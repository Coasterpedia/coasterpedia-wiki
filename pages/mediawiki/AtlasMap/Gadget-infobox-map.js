/*
 * infobox-map.js
 *
 * Mounts one infobox map per .cpInfoboxMap element.
 *
 * NOT an entry point, despite mounting things: a package gadget executes only
 * the first file in its Gadgets-definition line. This file is require()d and
 * called by atlas-map.js, which is that first file. Moving the mounting back
 * to module scope here would make it dead code again.
 *
 * Module:Maps emits the element already holding its data:
 *
 *   <div class="cpInfoboxMap cp-imap">
 *     <div class="cp-map-data" style="display:none">{"rows":[…]}</div>
 *   </div>
 *
 * The payload may also carry "lifecycle", which names what this scope's
 * toggle asks -- see Module:Maps spec.lifecycle. Absent means "operating".
 *
 * so there is no request to make. Vue replaces the element's content when it
 * mounts, which is why the payload is read out first.
 */
'use strict';

const Main = require( './infobox-map-main.vue' );

/**
 * The map data hidden in a placeholder, or null if it is malformed.
 *
 * Module:Maps wraps the JSON in mw.text.nowiki, so the characters arrive as
 * HTML entities; reading textContent is what decodes them back. Do not switch
 * this to innerHTML or a regex over the markup.
 *
 * @param {HTMLElement} el
 * @return {?{rows: Array, lifecycle: ?string}}
 */
function payload( el ) {
	const holder = el.querySelector( '.cp-map-data' );
	if ( !holder ) {
		return null;
	}
	try {
		const data = JSON.parse( holder.textContent.trim() );
		if ( !Array.isArray( data.rows ) ) {
			return null;
		}
		// An unknown name falls back to the default rather than breaking the
		// map: the gadget and the module deploy separately, so a payload can
		// name a lifecycle this copy has never heard of.
		return { rows: data.rows, lifecycle: data.lifecycle || null };
	} catch ( e ) {
		mw.log.error( 'InfoboxMap: could not parse the map payload', e );
		return null;
	}
}

/** Mount every infobox map on the page. Called by atlas-map.js. */
function mount() {
	document.querySelectorAll( '.cpInfoboxMap' ).forEach( function ( el ) {
		const data = payload( el );
		// A placeholder with nothing in it is a bug upstream, not something to
		// render: leaving the (hidden) element alone shows no map rather than an
		// empty grey box where the map should be.
		if ( !data || !data.rows.length ) {
			return;
		}
		Vue.createMwApp( Main, {
			rows: data.rows,
			lifecycle: data.lifecycle,
		} ).mount( el );
	} );
}

module.exports = { mount: mount };
