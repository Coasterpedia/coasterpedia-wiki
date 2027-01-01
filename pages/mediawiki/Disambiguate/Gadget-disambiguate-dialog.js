/**
 * disambiguate-dialog.js — Gadget:DisambiguateDialog (hidden)
 *
 * Package main for the dialog. Loaded on demand by Gadget:Disambiguate's page
 * tools link; exports open() so the caller can reach it through require().
 */
const Dialog = require( './disambiguate-dialog.vue' );

let vm = null;

module.exports = {
	/**
	 * @param {Object} payload
	 * @param {string} payload.page  the article taking a qualified title
	 * @param {'attraction'|'park'|'product'} payload.kind
	 */
	open: function ( payload ) {
		if ( !vm ) {
			const mount = document.createElement( 'div' );
			mount.className = 'disambiguateDialog';
			document.body.appendChild( mount );
			vm = Vue.createMwApp( Dialog, {} ).mount( mount );
		}
		vm.open( payload );
	}
};
