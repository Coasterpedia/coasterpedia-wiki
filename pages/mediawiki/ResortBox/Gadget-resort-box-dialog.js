/**
 * resort-box-dialog.js — Gadget:ResortBoxDialog (hidden)
 *
 * Package main for the dialog. Loaded on demand by Gadget:ResortBox's page
 * tools link; exports open() so the caller can reach it through require().
 */
const Dialog = require( './resort-box-dialog.vue' );

let vm = null;

module.exports = {
	/**
	 * @param {Object} payload
	 * @param {string} payload.page  the park the dialog was opened on
	 */
	open: function ( payload ) {
		if ( !vm ) {
			const mount = document.createElement( 'div' );
			mount.className = 'resortBoxDialog';
			document.body.appendChild( mount );
			vm = Vue.createMwApp( Dialog, {} ).mount( mount );
		}
		vm.open( payload );
	}
};
