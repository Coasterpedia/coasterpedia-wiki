/**
 * resort-box.js — Gadget:ResortBox
 *
 * Adds "Resort box" to the page tools menu on park articles. That is all this
 * file does: the dialog is a separate hidden gadget (ResortBoxDialog), fetched
 * on the first click, so a park view that never uses it costs one small script
 * and no Vue.
 *
 * Gated in the definition on rights=edit, namespace 0 and action=view; here on
 * the park infobox's category, a named account and the current revision.
 */
( function () {
	'use strict';

	const named = mw.user.isNamed ? mw.user.isNamed() : !mw.user.isAnon();
	if ( !named || !mw.config.get( 'wgIsArticle' ) || !mw.config.get( 'wgIsProbablyEditable' ) ||
		mw.config.get( 'wgRevisionId' ) !== mw.config.get( 'wgCurRevisionId' ) ) {
		return;
	}

	// Module:Infobox/park files every park here.
	const cats = mw.config.get( 'wgCategories' ) || [];
	if ( cats.indexOf( 'Amusement parks by name' ) === -1 ) {
		return;
	}

	$( function () {
		const link = mw.util.addPortletLink(
			'p-cactions', '#', 'Resort box', 'ca-resort-box',
			'Make a resort box listing this park and its sister parks, or edit the one it is in, and add it to each park\'s page'
		);
		if ( !link ) {
			return;
		}
		link.addEventListener( 'click', function ( ev ) {
			ev.preventDefault();
			mw.loader.using( 'ext.gadget.ResortBoxDialog' ).then( function ( require ) {
				require( 'ext.gadget.ResortBoxDialog' ).open( {
					page: mw.config.get( 'wgPageName' ).replace( /_/g, ' ' )
				} );
			} );
		} );
	} );
}() );
