/**
 * patrol-main.js — Gadget:PatrolCore (hidden, package)
 *
 * Package main. Loaded on demand by Gadget:Patrol's loader, which is the only
 * thing that runs on ordinary page views; this file brings Vue and Codex, so it
 * is fetched only on the patrol page or when a patroller opens the fix dialog.
 */
const App = require( './patrol-app.vue' );
const FixDialog = require( './patrol-fix-dialog.vue' );

let fix = null;

module.exports = {
	mountApp: function ( el ) {
		el.textContent = '';
		Vue.createMwApp( App, {} ).mount( el );
	},
	openFix: function ( info ) {
		if ( !fix ) {
			const mount = document.createElement( 'div' );
			document.body.appendChild( mount );
			fix = Vue.createMwApp( FixDialog, {} ).mount( mount );
		}
		fix.open( info );
	}
};
