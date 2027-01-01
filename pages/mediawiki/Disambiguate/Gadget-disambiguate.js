/**
 * disambiguate.js — Gadget:Disambiguate
 *
 * Adds "Disambiguate" to the page tools menu on attraction, park and product
 * articles whose title has no qualifier yet. That is all this file does: the
 * dialog is a separate hidden gadget (DisambiguateDialog), fetched on the
 * first click, so the article views that never use it cost one small script
 * and no Vue.
 *
 * Gated in the definition on rights=move, namespace 0 and action=view; here on
 * the infobox's category, the current revision and an unqualified title.
 */
( function () {
	'use strict';

	if ( !mw.config.get( 'wgIsArticle' ) || mw.config.get( 'wgIsRedirect' ) ||
		mw.config.get( 'wgRevisionId' ) !== mw.config.get( 'wgCurRevisionId' ) ) {
		return;
	}

	// "Freefall (Zolotaya Bukhta)" already says which one it is. A second
	// Freefall at the same park gets "(…; opened 2009)" from the move dialog,
	// with no disambiguation page between the two.
	const title = mw.config.get( 'wgTitle' );
	if ( /\)\s*$/.test( title ) ) {
		return;
	}

	// The "… by name" category each infobox module files its page under.
	const KINDS = [
		{ kind: 'attraction', re: /^(Rides|Water slides|(Roller|Alpine|Powered) coasters) by name$/ },
		{ kind: 'park', re: /^Amusement parks by name$/ },
		{ kind: 'product', re: /^Products by name$/ }
	];
	const cats = mw.config.get( 'wgCategories' ) || [];
	const hit = KINDS.filter( function ( k ) {
		return cats.some( function ( c ) { return k.re.test( c ); } );
	} )[ 0 ];
	if ( !hit ) {
		return;
	}

	$( function () {
		const link = mw.util.addPortletLink(
			'p-cactions', '#', 'Disambiguate', 'ca-disambiguate',
			'Move this page to a title that says which one it is, and make "' + title +
				'" a disambiguation page'
		);
		if ( !link ) {
			return;
		}
		link.addEventListener( 'click', function ( ev ) {
			ev.preventDefault();
			mw.loader.using( 'ext.gadget.DisambiguateDialog' ).then( function ( require ) {
				require( 'ext.gadget.DisambiguateDialog' ).open( {
					page: mw.config.get( 'wgPageName' ).replace( /_/g, ' ' ),
					kind: hit.kind
				} );
			} );
		} );
	} );
}() );
