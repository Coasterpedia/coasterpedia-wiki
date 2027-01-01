/**
 * add-attractions.js — Gadget:AddAttractions
 *
 * Adds "Add water slides" to the page tools menu on park articles. That is all
 * this file does: the dialog is a separate hidden gadget
 * (AddAttractionsDialog), fetched on the first click, so a park view that
 * never uses it costs one small script and no Vue.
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

	// Module:Infobox/park files every park here; attractions and companies
	// have infoboxes too and must not get the link.
	const cats = mw.config.get( 'wgCategories' ) || [];
	if ( cats.indexOf( 'Amusement parks by name' ) === -1 ) {
		return;
	}

	$( function () {
		const link = mw.util.addPortletLink(
			'p-cactions', '#', 'Add water slides', 'ca-add-attractions',
			'Create pages for this park\'s water slides, placed on a satellite map, and add them to its table'
		);
		if ( !link ) {
			return;
		}
		link.addEventListener( 'click', function ( ev ) {
			ev.preventDefault();
			// A Matomo event, so opened can be set against created.
			( window._paq = window._paq || [] ).push( [ 'trackEvent', 'Add attractions', 'Opened', 'Water slides' ] );
			mw.loader.using( 'ext.gadget.AddAttractionsDialog' ).then( function ( require ) {
				require( 'ext.gadget.AddAttractionsDialog' ).open( {
					page: mw.config.get( 'wgPageName' ).replace( /_/g, ' ' )
				} );
			} );
		} );
	} );
}() );
