/**
 * coord-picker-history.js
 *
 * The Historic basemap's state, for any dialog built on coord-picker-map.js
 * (CoordPicker, AddAttractions): the captures under the map centre, the one
 * showing, and the basemap switch that turns it on. The dialog supplies the
 * row under the map; the markup is the same in each (.cpk-history).
 */
'use strict';

const { ref, computed } = require( 'vue' );
const mapMod = require( './coord-picker-map.js' );

const BASEMAPS = [
	{ value: 'satellite', label: 'Satellite' },
	{ value: 'historic', label: 'Historic' },
	{ value: 'map', label: 'Map' }
];

// A capture's date, as the reader picks it and as an edit summary names it.
// If the metadata service didn't answer in time, the release date bounds it.
function captureLabel( e ) {
	if ( typeof e.captured !== 'number' ) {
		const d = new Date( e.published + 'T00:00:00Z' );
		return 'Before ' + d.toLocaleDateString( 'en-GB', { month: 'long', year: 'numeric', timeZone: 'UTC' } );
	}
	return new Date( e.captured ).toLocaleDateString( 'en-GB',
		{ day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' } );
}

/**
 * @param {Function} getMap returns the dialog's PickerMap, or null
 * @return {Object} refs and functions for the dialog to return from setup()
 */
function useHistoricImagery( getMap ) {
	const basemap = ref( 'satellite' );
	// The captures under the map centre, newest first, and the release
	// showing. Kept across areas: a release is a whole world, so the one
	// chosen stays valid wherever the map goes.
	const history = ref( [] );
	const historyState = ref( 'idle' ); // idle | loading | ready | none | error
	// Another area's list on its way: the old one stays, inert, dim past 200ms.
	const historyBusy = ref( false );
	const historyDim = ref( false );
	const release = ref( null );
	let dimTimer = null;
	let historyKey = '';
	let historySeq = 0;
	let shownPublished = '';

	function live() {
		const pm = getMap();
		return pm && pm.map ? pm : null;
	}

	const historyItems = computed( function () {
		return history.value.map( function ( e ) {
			return { value: e.release, label: captureLabel( e ) };
		} );
	} );
	const releaseIndex = computed( function () {
		for ( let i = 0; i < history.value.length; i++ ) {
			if ( history.value[ i ].release === release.value ) { return i; }
		}
		return -1;
	} );
	const releaseEntry = computed( function () {
		return releaseIndex.value === -1 ? null : history.value[ releaseIndex.value ];
	} );

	function showRelease( entry ) {
		release.value = entry.release;
		shownPublished = entry.published;
		const pm = live();
		if ( pm && basemap.value === 'historic' ) { pm.setBasemap( 'historic', entry ); }
	}

	const releaseValue = computed( {
		get: function () { return release.value; },
		set: function ( v ) {
			const e = history.value.filter( function ( h ) { return h.release === v; } )[ 0 ];
			if ( e ) { showRelease( e ); }
		}
	} );

	// +1 is older, -1 newer: the list runs newest first.
	function canStep( dir ) {
		const i = releaseIndex.value + dir;
		return historyState.value === 'ready' && !historyBusy.value && releaseIndex.value !== -1 &&
			i >= 0 && i < history.value.length;
	}
	function step( dir ) {
		if ( canStep( dir ) ) { showRelease( history.value[ releaseIndex.value + dir ] ); }
	}

	// The capture under the map that the release showing shows: the newest
	// one published by then. Nothing yet, the oldest: what has gone is why
	// anyone looks.
	function settle() {
		const list = history.value;
		if ( releaseIndex.value !== -1 ) {
			// Still on offer. On the first open the layer isn't on yet.
			const pm = live();
			if ( !pm || pm.baseName !== 'historic' ) { showRelease( releaseEntry.value ); }
			return;
		}
		const pick = shownPublished && list.filter( function ( e ) {
			return e.published <= shownPublished;
		} )[ 0 ];
		showRelease( pick || list[ list.length - 1 ] );
	}

	function setBusy( on ) {
		clearTimeout( dimTimer );
		historyBusy.value = on;
		historyDim.value = false;
		if ( on ) {
			dimTimer = setTimeout( function () { historyDim.value = true; }, 200 );
		}
	}

	// Asked again only when the centre reaches another ~10 km tile. Until it
	// answers, the map keeps what it shows and the row its list (DR-007).
	function loadHistory() {
		const pm = live();
		if ( !pm ) { return; }
		const c = pm.state();
		const key = mapMod.areaKey( c.lat, c.lon );
		if ( key === historyKey ) { return; }
		historyKey = key;
		const seq = ++historySeq;
		if ( history.value.length ) {
			setBusy( true );
		} else {
			historyState.value = 'loading';
		}
		mapMod.waybackHistory( c.lat, c.lon ).then( function ( list ) {
			if ( seq !== historySeq ) { return; }
			setBusy( false );
			history.value = list;
			if ( !list.length ) {
				historyState.value = 'none';
				return;
			}
			historyState.value = 'ready';
			settle();
		}, function () {
			if ( seq !== historySeq ) { return; }
			setBusy( false );
			historyKey = '';
			if ( !history.value.length ) { historyState.value = 'error'; }
		} );
	}

	/** Call after every move or zoom. */
	function onMapChange() {
		if ( basemap.value === 'historic' ) { loadHistory(); }
	}

	/** Call once a new map is built: its layer starts on satellite. */
	function onMapBuilt() {
		historyKey = '';
		onMapChange();
	}

	function setBasemap( value ) {
		basemap.value = value;
		const pm = live();
		if ( !pm ) { return; }
		if ( value !== 'historic' ) {
			pm.setBasemap( value );
			return;
		}
		// Until the list arrives the current layer stays; loadHistory puts the
		// oldest capture on.
		if ( releaseEntry.value ) { pm.setBasemap( 'historic', releaseEntry.value ); }
		historyKey = '';
		loadHistory();
	}

	/** What a pin was placed on, for an edit summary. */
	function imageryPhrase() {
		return basemap.value === 'historic' && releaseEntry.value ?
			captureLabel( releaseEntry.value ).replace( /^Before/, 'before' ) + ' satellite imagery' :
			'a satellite map';
	}

	return {
		BASEMAPS: BASEMAPS,
		basemap: basemap,
		historyState: historyState,
		historyBusy: historyBusy,
		historyDim: historyDim,
		historyItems: historyItems,
		releaseValue: releaseValue,
		canStep: canStep,
		step: step,
		setBasemap: setBasemap,
		onMapChange: onMapChange,
		onMapBuilt: onMapBuilt,
		imageryPhrase: imageryPhrase
	};
}

module.exports = {
	useHistoricImagery: useHistoricImagery,
	captureLabel: captureLabel
};
