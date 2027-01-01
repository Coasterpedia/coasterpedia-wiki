/**
 * coord-picker-dialog.js — Gadget:CoordPickerDialog (hidden)
 *
 * Package main for the picker. Loaded on demand by Gadget:CoordPicker's links;
 * exports open() so the caller can reach it through require().
 */
const Dialog = require( './coord-picker-dialog.vue' );

let vm = null;

module.exports = {
	/**
	 * @param {Object} payload
	 * @param {Object} payload.park     { page, name }
	 * @param {?Array} payload.center   [lat, lon] to open on, or null to search
	 * @param {string} payload.query    "Name, Town, Country", for that search
	 * @param {Array} payload.placed    [[name, lat, lon]] already on the map
	 * @param {Array} payload.savedPins the same, placed this visit (kept by the caller)
	 * @param {Array} payload.rows      [{ page, name, word, kind, done }]
	 * @param {number} payload.index    the row clicked
	 * @param {Function} payload.onSaved  called with the page just saved, lat, lon
	 * @param {Promise} [payload.ready]  fills in center / placed / query; the map waits
	 * @param {string} [payload.purge]   the park page to purge, if not payload.park.page
	 */
	open: function ( payload ) {
		if ( !vm ) {
			const mount = document.createElement( 'div' );
			mount.className = 'coordPickerDialog';
			document.body.appendChild( mount );
			vm = Vue.createMwApp( Dialog, {} ).mount( mount );
		}
		vm.open( payload );
	}
};
