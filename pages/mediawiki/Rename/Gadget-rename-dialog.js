/**
 * rename-dialog.js — Gadget:RenameDialog (hidden)
 *
 * Package main for the dialog. Loaded on demand by Gadget:Rename's page tools
 * link; exports open() so the caller can reach it through require().
 */
const Dialog = require( './rename-dialog.vue' );

let vm = null;

module.exports = {
	/**
	 * @param {Object} payload
	 * @param {string} payload.page  the article the link was on
	 * @param {'attraction'|'park'|'product'|'manufacturer'} payload.kind
	 */
	open: function ( payload ) {
		if ( !vm ) {
			const mount = document.createElement( 'div' );
			mount.className = 'renameDialog';
			document.body.appendChild( mount );
			vm = Vue.createMwApp( Dialog, {} ).mount( mount );
		}
		vm.open( payload );
	}
};
