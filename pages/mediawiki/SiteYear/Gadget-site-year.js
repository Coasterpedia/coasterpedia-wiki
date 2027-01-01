/**
 * site-year.js — Gadget:SiteYear
 *
 * Loads only on pages in Category:Year on Coasterpedia (Module:SiteYear adds
 * it), with the SiteYearStyles peer. Draws every track Module:SiteYear left a
 * mount for, then, for a signed-in editor, swaps the logged-out invitation
 * for their own year.
 */
'use strict';

var track = require( './site-year-track.js' );
var mine = require( './site-year-mine.js' );

function init( $content ) {
	var root = $content[ 0 ] && $content[ 0 ].querySelector( '.sy' );
	if ( !root || root.getAttribute( 'data-sy-ready' ) ) {
		return;
	}
	root.setAttribute( 'data-sy-ready', '1' );

	root.querySelectorAll( '[data-sy-track]' ).forEach( function ( mount ) {
		var kind = mount.getAttribute( 'data-sy-track' );
		if ( kind === 'ghost' && mw.user.isNamed() ) {
			return; // replaced below
		}
		var raw = mount.getAttribute( 'data-sy-months' );
		var vals = raw ? raw.split( ',' ).map( Number ) : null;
		track.draw( mount, vals, kind, mount.getAttribute( 'data-sy-unit' ) || 'edits' );
	} );

	var section = root.querySelector( '[data-sy-mine]' );
	if ( section && mw.user.isNamed() ) {
		mine.start( section );
	}
}

mw.hook( 'wikipage.content' ).add( init );
