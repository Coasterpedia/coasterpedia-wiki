/**
 * relocate-dialog.js — Gadget:RelocateDialog (hidden)
 *
 * Package main for the dialog. Loaded on demand by Gadget:Relocate's menu link;
 * exports open() so the caller can reach it through require().
 */
const Dialog = require( './relocate-dialog.vue' );

let vm = null;

module.exports = {
	open: function ( payload ) {
		if ( !vm ) {
			const mount = document.createElement( 'div' );
			mount.className = 'relocateDialog';
			document.body.appendChild( mount );
			vm = Vue.createMwApp( Dialog, {} ).mount( mount );
		}
		vm.open( payload );
	}
};
