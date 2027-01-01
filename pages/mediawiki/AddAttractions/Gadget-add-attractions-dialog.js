/**
 * add-attractions-dialog.js — Gadget:AddAttractionsDialog (hidden)
 *
 * Package main for the dialog. Loaded on demand by Gadget:AddAttractions'
 * page tools link; exports open() so the caller can reach it through require().
 */
const Dialog = require( './add-attractions-dialog.vue' );

let vm = null;

module.exports = {
	/**
	 * @param {Object} payload
	 * @param {string} payload.page  the park article
	 */
	open: function ( payload ) {
		if ( !vm ) {
			const mount = document.createElement( 'div' );
			mount.className = 'addAttractionsDialog';
			document.body.appendChild( mount );
			vm = Vue.createMwApp( Dialog, {} ).mount( mount );
		}
		vm.open( payload );
	}
};
