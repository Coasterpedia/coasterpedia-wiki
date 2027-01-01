/**
 * article-creator.js — Gadget:ArticleCreator
 *
 * Replaces the Article Creator's wall of buttons with three questions on one
 * page: what the article is about, what kind, and its name. Attractions also
 * ask for the park, and a park with an article fills in where it is.
 *
 * Mounts on `.cp-article-creator`. What the container holds before this runs
 * ({{Create header|new}}) is the no-JS fallback, and stays for anyone the
 * gadget doesn't load for. Optional data-kind / data-option start the flow
 * part-way, for a sub-page that wants to.
 *
 * Loaded only on pages in Category:Article Creation (see the definition).
 */
'use strict';

const App = require( './article-creator-app.vue' );

$( function () {
	// Logged-out readers can't create pages here ('*' has no edit right), so
	// they keep the fallback and its log-in line. The definition gates on
	// rights=edit too; this holds if that line ever changes.
	if ( mw.config.get( 'wgUserName' ) === null ) { return; }
	const mount = document.querySelector( '.cp-article-creator' );
	if ( !mount || mount.dataset.cpMounted ) { return; }
	// Also what lifts article-creator-loading.css, which hides the fallback
	// from first paint so it never flashes before the app replaces it.
	mount.dataset.cpMounted = '1';
	Vue.createMwApp( App, {
		startKind: mount.dataset.kind || '',
		startOption: mount.dataset.option || ''
	} ).mount( mount );
} );
