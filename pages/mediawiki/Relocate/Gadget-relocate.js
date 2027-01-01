/**
 * relocate.js — Gadget:Relocate
 *
 * Adds "Relocate" to the page tools menu on attraction articles. That is all
 * this file does: the dialog is a separate hidden gadget (RelocateDialog),
 * fetched on the first click, so the ~25,000 article views that never use it
 * cost one small script and no Vue.
 *
 * Gated in the definition on rights=edit, namespace 0 and action=view. The
 * infobox check here is only whether to show the link; the dialog reads the
 * wikitext and refuses anything it can't relocate.
 */
( function () {
	'use strict';

	if ( !mw.config.get( 'wgIsArticle' ) ||
		mw.config.get( 'wgRevisionId' ) !== mw.config.get( 'wgCurRevisionId' ) ) {
		return;
	}

	// Ride, coaster and water slide articles, by the "… by name" category each
	// of their infobox modules files the page under. Parks and companies have
	// infoboxes too and must not get the link.
	const BY_NAME = /^(Rides|Water slides|(Roller|Alpine|Powered) coasters) by name$/;
	const cats = mw.config.get( 'wgCategories' ) || [];
	if ( !cats.some( function ( c ) { return BY_NAME.test( c ); } ) ) {
		return;
	}

	$( function () {
		const link = mw.util.addPortletLink(
			'p-cactions', '#', 'Relocate', 'ca-relocate',
			'Record that this attraction has moved to another park, a showman, or storage'
		);
		if ( !link ) {
			return;
		}
		link.addEventListener( 'click', function ( ev ) {
			ev.preventDefault();
			mw.loader.using( 'ext.gadget.RelocateDialog' ).then( function ( require ) {
				require( 'ext.gadget.RelocateDialog' ).open( { title: mw.config.get( 'wgPageName' ) } );
			} );
		} );
	} );
}() );
