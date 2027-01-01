/**
 * patrol.js — Gadget:Patrol
 *
 * The only part of the patrol tool on ordinary page views, and only for
 * patrollers (rights=patrol). Two jobs, both cheap until used:
 *
 *   1. On Coasterpedia:Patrol, mount the tool into #cp-patrol-app.
 *   2. On the diff of your own edit that follows someone else's, offer
 *      "Tell <them> what changed". One API request, on diff views only.
 *
 * Everything with Vue in it is Gadget:PatrolCore, fetched on demand.
 */
( function () {
	'use strict';

	function core() {
		return mw.loader.using( 'ext.gadget.PatrolCore' ).then( function ( require ) {
			return require( 'ext.gadget.PatrolCore' );
		} );
	}

	$( function () {
		const mount = document.getElementById( 'cp-patrol-app' );
		if ( mount ) {
			mount.textContent = 'Loading the patrol tool…';
			core().then( function ( c ) {
				c.mountApp( mount );
			}, function () {
				mount.textContent = 'The patrol tool didn\'t load. Reload the page to try again.';
			} );
		}
	} );

	const newId = mw.config.get( 'wgDiffNewId' );
	const oldId = mw.config.get( 'wgDiffOldId' );
	const me = mw.config.get( 'wgUserName' );
	if ( !newId || !oldId || !me ) {
		return;
	}

	new mw.Api().get( {
		action: 'query', revids: oldId + '|' + newId, prop: 'revisions', rvprop: 'ids|user', formatversion: 2
	} ).then( function ( d ) {
		const page = ( d.query.pages || [] )[ 0 ];
		const revs = {};
		( page && page.revisions || [] ).forEach( function ( r ) { revs[ r.revid ] = r; } );
		const theirs = revs[ oldId ], mine = revs[ newId ];
		if ( !page || ( d.query.pages || [] ).length !== 1 || !theirs || !mine ||
			mine.user !== me || !theirs.user || theirs.user === me ) {
			return;
		}
		$( function () {
			const table = document.querySelector( 'table.diff' );
			if ( !table ) {
				return;
			}
			const bar = document.createElement( 'div' );
			bar.className = 'pt-fixbar';
			const btn = document.createElement( 'button' );
			btn.type = 'button';
			btn.className = 'pt-fixbar__btn';
			btn.textContent = 'Tell ' + theirs.user + ' what changed';
			btn.addEventListener( 'click', function () {
				core().then( function ( c ) {
					c.openFix( { user: theirs.user, page: page.title, oldid: oldId, newid: newId } );
				} );
			} );
			bar.appendChild( btn );
			table.parentNode.insertBefore( bar, table );
		} );
	} );
}() );
