/**
 * rename.js — Gadget:Rename
 *
 * Adds "Rename" to the page tools menu on attraction, park, product and
 * manufacturer articles. On a park the dialog renames the park, any of its
 * attractions, or both in one go; on a manufacturer it corrects the
 * manufacturer, its products, or both. That is all this file does: the dialog is a separate hidden gadget
 * (RenameDialog), fetched on the first click, so the article views that never
 * use it cost one small script and no Vue.
 *
 * Gated in the definition on rights=move, namespace 0 and action=view; here on
 * the infobox's category and the current revision.
 */
( function () {
	'use strict';

	if ( !mw.config.get( 'wgIsArticle' ) || mw.config.get( 'wgIsRedirect' ) ||
		mw.config.get( 'wgRevisionId' ) !== mw.config.get( 'wgCurRevisionId' ) ) {
		return;
	}

	const cats = mw.config.get( 'wgCategories' ) || [];
	const has = function ( re ) {
		return cats.some( function ( c ) { return re.test( c ); } );
	};
	let kind = '';
	if ( has( /^(Rides|Water slides|(Roller|Alpine|Powered) coasters) by name$/ ) ) {
		// A placeholder title was never the attraction's name, so giving it a
		// real one is a move, not a rename to record in its history.
		if ( has( /^Articles with a placeholder title$/ ) ) {
			return;
		}
		kind = 'attraction';
	} else if ( has( /^Amusement parks by name$/ ) ) {
		kind = 'park';
	} else if ( has( /^Products by name$/ ) ) {
		kind = 'product';
	} else if ( has( /^Manufacturers by name$/ ) ) {
		kind = 'manufacturer';
	} else {
		return;
	}

	const TIPS = {
		attraction: 'Give this attraction its new name. This moves the page, records the old name, and updates the park’s table',
		park: 'Give this park or its attractions their new names. This moves each page, records the old name, and updates the park’s tables',
		product: 'Correct this product’s name or title. This moves the page and its category, and lists the links still to change',
		manufacturer: 'Correct this manufacturer’s name, or its products’. This moves each page and its categories, and lists the links still to change'
	};

	$( function () {
		const link = mw.util.addPortletLink( 'p-cactions', '#', 'Rename', 'ca-rename', TIPS[ kind ] );
		if ( !link ) {
			return;
		}
		link.addEventListener( 'click', function ( ev ) {
			ev.preventDefault();
			mw.loader.using( 'ext.gadget.RenameDialog' ).then( function ( require ) {
				require( 'ext.gadget.RenameDialog' ).open( {
					page: mw.config.get( 'wgPageName' ).replace( /_/g, ' ' ),
					kind: kind
				} );
			} );
		} );
	} );
}() );
