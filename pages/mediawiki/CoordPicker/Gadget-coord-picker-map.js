/**
 * coord-picker-map.js
 *
 * The Leaflet half of the dialog. Viewing, the page's own coordinate is a pin.
 * Placing, the reader moves the map under a fixed cross rather than dropping a
 * pin: the same gesture with a finger or a mouse, and the point never hides
 * under the thing marking it. A click or tap on the map then brings that spot
 * to the cross.
 */
'use strict';

// Same pinned build and the same "use whatever is already here" rule as
// AtlasMap's atlas-map-api.js, so the wiki keeps one Leaflet origin. A park
// page usually has it already, from the infobox map.
const LEAFLET_JS = 'https://unpkg.com/leaflet@1.9.4/dist/leaflet.js';
const LEAFLET_CSS = 'https://unpkg.com/leaflet@1.9.4/dist/leaflet.css';
let leafletPromise = null;

function ensureLeaflet() {
	if ( window.L && window.L.map ) {
		return Promise.resolve( window.L );
	}
	if ( !leafletPromise ) {
		leafletPromise = new Promise( function ( resolve, reject ) {
			if ( !document.querySelector( 'link[href="' + LEAFLET_CSS + '"]' ) ) {
				const css = document.createElement( 'link' );
				css.rel = 'stylesheet';
				css.href = LEAFLET_CSS;
				document.head.appendChild( css );
			}
			const script = document.createElement( 'script' );
			script.src = LEAFLET_JS;
			script.onload = function () {
				if ( window.L && window.L.map ) {
					resolve( window.L );
				} else {
					reject( new Error( 'Leaflet loaded but window.L is missing' ) );
				}
			};
			script.onerror = function () {
				leafletPromise = null;
				reject( new Error( 'Could not load Leaflet' ) );
			};
			document.head.appendChild( script );
		} );
	}
	return leafletPromise;
}

// Satellite is the point of the picker. The map is OSM's standard style, the
// only free one that draws coaster track and labels rides (see map-chrome.js),
// which is often how a reader tells which roof is which.
const BASEMAPS = {
	satellite: {
		url: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
		// The service's own copyrightText (MapServer?f=json), which it changes:
		// Maxar became Vantor in 2025.
		attribution: 'Esri, Vantor, Earthstar Geographics, and the GIS User Community',
		maxNativeZoom: 19
	},
	map: {
		url: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
		attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors',
		maxNativeZoom: 19
	}
};

// How deep World Imagery goes varies by place: past it, Esri serves a grey
// "Map data not yet available" tile rather than a 404, so Leaflet can't tell.
// Its tilemap endpoint can: data [1] where a real tile exists. The layer's
// maxNativeZoom is capped there, and Leaflet enlarges the last real tile.
const TILEMAP = 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tilemap/';
// Coverage is asked once per z12 tile, about 10 km across.
const PROBE_GRID = 12;
const imageryCache = {};

/** Slippy-map tile holding a point. */
function tileAt( lat, lon, z ) {
	const n = Math.pow( 2, z );
	const r = lat * Math.PI / 180;
	return {
		x: Math.floor( ( lon + 180 ) / 360 * n ),
		y: Math.floor( ( 1 - Math.log( Math.tan( r ) + 1 / Math.cos( r ) ) / Math.PI ) / 2 * n )
	};
}

function probeKey( lat, lon ) {
	const t = tileAt( lat, lon, PROBE_GRID );
	return t.x + '/' + t.y;
}

/**
 * The deepest zoom with real imagery at a point, 19 at most. Walks down from
 * 19, so most of the world costs one request. Resolves 19 if the service
 * can't be asked: the grey tiles are the old behaviour, not a new failure.
 *
 * @return {Promise<number>}
 */
function imageryZoom( lat, lon ) {
	const key = probeKey( lat, lon );
	if ( !imageryCache[ key ] ) {
		const tryZoom = function ( z ) {
			if ( z <= PROBE_GRID ) {
				return Promise.resolve( PROBE_GRID );
			}
			const t = tileAt( lat, lon, z );
			return fetch( TILEMAP + z + '/' + t.y + '/' + t.x + '/1/1' ).then( function ( r ) {
				return r.ok ? r.json() : null;
			} ).then( function ( j ) {
				if ( !j || !Array.isArray( j.data ) ) {
					return BASEMAPS.satellite.maxNativeZoom;
				}
				return j.data[ 0 ] === 1 ? z : tryZoom( z - 1 );
			} );
		};
		imageryCache[ key ] = tryZoom( BASEMAPS.satellite.maxNativeZoom ).then( null, function () {
			return BASEMAPS.satellite.maxNativeZoom;
		} );
	}
	return imageryCache[ key ];
}

// Historic is Esri's World Imagery Wayback: every release of World Imagery
// since February 2014, each a complete world, served as tiles by release
// number. Most releases change nothing in a given place, so the list offered
// is only the ones whose imagery there differs, each dated by its capture.
const WAYBACK_CONFIG = 'https://s3-us-west-2.amazonaws.com/config.maptiles.arcgis.com/waybackconfig.json';
const WAYBACK_TILES = 'https://wayback.maptiles.arcgis.com/arcgis/rest/services/World_Imagery/WMTS/1.0.0/default028mm/MapServer/tile/';
const WAYBACK_TILEMAP = 'https://wayback.maptiles.arcgis.com/arcgis/rest/services/World_Imagery/MapServer/tilemap/';
// Changes are looked for at the zoom a pin is placed at.
const HISTORY_ZOOM = 17;
// How long the list waits for capture dates, and how many times each is
// asked meanwhile (see captureAt). Past the wait a capture keeps its
// release's bound.
const DATE_WAIT = 3000;
const DATE_TRIES = 3;
let releasesPromise = null;
const historyCache = {};

/** Every release, newest first: [{ num, published: 'YYYY-MM-DD', metadata }]. */
function waybackReleases() {
	if ( !releasesPromise ) {
		releasesPromise = fetch( WAYBACK_CONFIG ).then( function ( r ) {
			if ( !r.ok ) { throw new Error( 'Wayback config ' + r.status ); }
			return r.json();
		} ).then( function ( conf ) {
			return Object.keys( conf ).map( function ( k ) {
				const m = /(\d{4}-\d\d-\d\d)/.exec( conf[ k ].itemTitle || '' );
				return { num: Number( k ), published: m ? m[ 1 ] : '', metadata: conf[ k ].metadataLayerUrl };
			} ).filter( function ( r ) {
				return r.published;
			} ).sort( function ( a, b ) {
				return a.published < b.published ? 1 : a.published > b.published ? -1 : 0;
			} );
		} );
		releasesPromise.then( null, function () { releasesPromise = null; } );
	}
	return releasesPromise;
}

/**
 * When and by whom one release's imagery at a point was captured. The
 * metadata service has a layer per zoom, 0 for 23 down to 13 for 10.
 *
 * It answers most queries in under a second and a few in fifteen, at random:
 * the same query again is usually quick. So an unanswered one is asked again
 * each second, and the first answer wins. `try` keeps the browser from
 * folding the repeats into the one still waiting.
 *
 * @return {Promise<{captured: ?number, provider: string, maxZoom: ?number}>}
 */
function captureAt( release, lat, lon ) {
	const none = { captured: null, provider: '', maxZoom: null };
	if ( !release.metadata ) { return Promise.resolve( none ); }
	const url = release.metadata + '/' + ( 23 - HISTORY_ZOOM ) + '/query?f=json' +
		'&geometry=' + lon + ',' + lat + '&geometryType=esriGeometryPoint&inSR=4326' +
		'&spatialRel=esriSpatialRelIntersects&outFields=SRC_DATE2,NICE_DESC,MaxMapLevel&returnGeometry=false';
	return new Promise( function ( resolve ) {
		let done = false;
		let failed = 0;
		const timers = [];
		function finish( v ) {
			if ( done ) { return; }
			done = true;
			timers.forEach( clearTimeout );
			resolve( v );
		}
		function attempt( n ) {
			fetch( url + '&try=' + n ).then( function ( r ) {
				return r.ok ? r.json() : null;
			} ).then( function ( j ) {
				const a = j && j.features && j.features[ 0 ] && j.features[ 0 ].attributes;
				finish( a ? {
					captured: typeof a.SRC_DATE2 === 'number' ? a.SRC_DATE2 : null,
					provider: a.NICE_DESC || '',
					maxZoom: typeof a.MaxMapLevel === 'number' ? a.MaxMapLevel : null
				} : none );
			}, function () {
				if ( ++failed === DATE_TRIES ) { finish( none ); }
			} );
		}
		for ( let n = 0; n < DATE_TRIES; n++ ) {
			timers.push( setTimeout( attempt, n * 1000, n + 1 ) );
		}
	} );
}

/**
 * The releases whose imagery at a point differs, newest first. A tilemap
 * answer names in `select` the release its tile first appeared in, which
 * settles every release between the two. So: one release per year at once,
 * then, round by round, the release just older than each capture found,
 * until every gap is settled. Begemot's 19 captures in 200 releases take
 * four rounds rather than 19 requests in a row. Asked once per z12 tile.
 *
 * The list arrives once, whole: dated, and with a capture that two releases
 * carry offered once, from the deeper (Begemot's 2023 capture goes to z19 in
 * one release, z18 in the next), then the newer. A list that reorders and
 * shrinks while it is read is worse than a short wait.
 *
 * @return {Promise<Array<{release:number, published:string, captured:?number,
 *   provider:string, maxZoom:?number}>>}
 */
function waybackHistory( lat, lon ) {
	const key = probeKey( lat, lon );
	if ( !historyCache[ key ] ) {
		const t = tileAt( lat, lon, HISTORY_ZOOM );
		historyCache[ key ] = waybackReleases().then( function ( releases ) {
			const at = {};
			releases.forEach( function ( r, i ) { at[ r.num ] = i; } );
			const settled = {};
			const asked = {};
			const found = {};
			// Releases from here on have no imagery at this zoom.
			let end = releases.length;

			function ask( i ) {
				asked[ i ] = true;
				return fetch( WAYBACK_TILEMAP + releases[ i ].num + '/' + HISTORY_ZOOM + '/' + t.y + '/' + t.x )
					.then( function ( r ) {
						return r.ok ? r.json() : null;
					} ).then( null, function () {
						// Unanswered settles nothing; the rest of the list stands.
						return null;
					} ).then( function ( j ) {
						if ( !j || !Array.isArray( j.data ) ) { return; }
						if ( j.data[ 0 ] !== 1 ) {
							end = Math.min( end, i );
							return;
						}
						const s = j.select && at[ j.select[ 0 ] ] !== undefined ?
							Math.max( at[ j.select[ 0 ] ], i ) : i;
						for ( let k = i; k <= s; k++ ) { settled[ k ] = true; }
						found[ s ] = true;
					} );
			}

			function round( list ) {
				return Promise.all( list.map( ask ) ).then( function () {
					const next = Object.keys( found ).map( Number ).map( function ( s ) {
						return s + 1;
					} ).filter( function ( i ) {
						return i < end && !settled[ i ] && !asked[ i ];
					} );
					return next.length ? round( next ) : null;
				} );
			}

			const first = [];
			let year = '';
			releases.forEach( function ( r, i ) {
				if ( r.published.slice( 0, 4 ) !== year ) {
					year = r.published.slice( 0, 4 );
					first.push( i );
				}
			} );
			return round( first ).then( function () {
				const none = { captured: null, provider: '', maxZoom: null };
				const deadline = new Promise( function ( resolve ) {
					setTimeout( function () { resolve( none ); }, DATE_WAIT );
				} );
				const list = Object.keys( found ).map( Number ).filter( function ( s ) {
					return s < end;
				} ).sort( function ( x, y ) {
					return x - y;
				} );
				return Promise.all( list.map( function ( s ) {
					return Promise.race( [ captureAt( releases[ s ], lat, lon ), deadline ] ).then( function ( c ) {
						return Object.assign( { release: releases[ s ].num, published: releases[ s ].published }, c );
					} );
				} ) );
			} );
		} ).then( function ( list ) {
			const best = {};
			list.forEach( function ( e ) {
				const b = best[ e.captured ];
				if ( e.captured !== null && ( !b || ( e.maxZoom || 0 ) > ( b.maxZoom || 0 ) ) ) {
					best[ e.captured ] = e;
				}
			} );
			return list.filter( function ( e ) {
				return e.captured === null || best[ e.captured ] === e;
			} );
		} );
		historyCache[ key ].then( null, function () { delete historyCache[ key ]; } );
	}
	return historyCache[ key ];
}

// Closer than this and a pin is a guess. At 17 a screen pixel is about a
// metre at the equator, less further north.
const MIN_ZOOM = 17;
// Below this the other attractions' names would pile on top of each other.
const LABEL_ZOOM = 16;

/**
 * Is motion off? Citizen zeroes CSS transitions for both settings, but
 * Leaflet animates in JS, so it has to be told (DR-007).
 */
function motionOff() {
	return document.documentElement.classList.contains( 'citizen-feature-performance-mode-clientpref-1' ) ||
		!!( window.matchMedia && window.matchMedia( '(prefers-reduced-motion: reduce)' ).matches );
}

/**
 * @param {HTMLElement} el
 * @param {Object} opts
 * @param {Function} opts.onChange  called after every move or zoom
 * @param {boolean} [opts.picking=true]  whether a click brings the spot to the cross
 */
function PickerMap( el, opts ) {
	this.el = el;
	this.onChange = opts.onChange;
	this.picking = opts.picking !== false;
	this.map = null;
	this.base = null;
	this.pins = null;
	this.subject = null;
	this.observer = null;
	this.baseName = 'satellite';
	this.native = BASEMAPS.satellite.maxNativeZoom;
	this.probed = '';
}

/**
 * @param {Object} L
 * @param {Object} view { center: [lat, lon], zoom } or { bounds: [[s, w], [n, e]] }
 * @param {string} basemap 'satellite' | 'map'
 */
PickerMap.prototype.init = function ( L, view, basemap ) {
	const still = motionOff();
	this.L = L;
	this.map = L.map( this.el, {
		zoomControl: true,
		maxZoom: 20,
		worldCopyJump: true,
		zoomAnimation: !still,
		fadeAnimation: !still,
		markerZoomAnimation: !still
	} );
	// No "Leaflet |" prefix: on a phone Esri's required credit already wraps.
	this.map.attributionControl.setPrefix( false );
	this.pins = L.layerGroup().addTo( this.map );
	this.setBasemap( basemap );
	this.setView( view, false );
	this.probe();

	const self = this;
	this.map.on( 'moveend zoomend', function () {
		self.el.classList.toggle( 'cpk-map--labels', self.map.getZoom() >= LABEL_ZOOM );
		self.probe();
		self.onChange();
	} );
	this.map.on( 'click', function ( e ) {
		if ( self.picking ) {
			self.map.panTo( e.latlng, { animate: !motionOff() } );
		}
	} );
	this.el.classList.toggle( 'cpk-map--labels', this.map.getZoom() >= LABEL_ZOOM );

	// The dialog sizes itself after this runs, and again on a phone rotating.
	if ( window.ResizeObserver ) {
		this.observer = new ResizeObserver( function () {
			if ( self.map ) {
				self.map.invalidateSize( { animate: false } );
			}
		} );
		this.observer.observe( this.el );
	}
};

/**
 * @param {string} name 'satellite' | 'map' | 'historic'
 * @param {Object} [entry] for 'historic', one of waybackHistory()'s entries
 */
PickerMap.prototype.setBasemap = function ( name, entry ) {
	if ( this.base ) {
		this.map.removeLayer( this.base );
	}
	if ( name === 'historic' && entry ) {
		this.baseName = 'historic';
		// Past the capture's own depth Wayback answers 404, which Leaflet
		// leaves blank; capped there, it enlarges the last real tile instead.
		this.base = this.L.tileLayer( WAYBACK_TILES + entry.release + '/{z}/{y}/{x}', {
			attribution: ( entry.provider ? entry.provider + ', via ' : '' ) + 'Esri World Imagery Wayback',
			maxNativeZoom: entry.maxZoom || HISTORY_ZOOM,
			maxZoom: 20
		} ).addTo( this.map );
		return;
	}
	const def = BASEMAPS[ name ] || BASEMAPS.satellite;
	this.baseName = BASEMAPS[ name ] ? name : 'satellite';
	this.base = this.L.tileLayer( def.url, {
		attribution: def.attribution,
		maxNativeZoom: this.baseName === 'satellite' ? this.native : def.maxNativeZoom,
		maxZoom: 20
	} ).addTo( this.map );
};

/**
 * Cap the satellite layer at the imagery the map centre actually has. Asked
 * again only when the centre reaches another z12 tile.
 */
PickerMap.prototype.probe = function () {
	const c = this.map.getCenter().wrap();
	const key = probeKey( c.lat, c.lng );
	if ( key === this.probed ) {
		return;
	}
	this.probed = key;
	const self = this;
	imageryZoom( c.lat, c.lng ).then( function ( z ) {
		if ( !self.map || self.probed !== key || z === self.native ) {
			return;
		}
		self.native = z;
		if ( self.baseName === 'satellite' ) {
			self.setBasemap( 'satellite' );
		}
	} );
};

PickerMap.prototype.setView = function ( view, animate ) {
	if ( view.bounds ) {
		this.map.fitBounds( view.bounds, { maxZoom: MIN_ZOOM, animate: !!animate && !motionOff() } );
	} else {
		this.map.setView( view.center, view.zoom, { animate: !!animate && !motionOff() } );
	}
};

/** One of the park's other attractions: a neutral dot and its name. */
PickerMap.prototype.addPin = function ( name, lat, lon ) {
	const L = this.L;
	// Not interactive, so a click beside one still brings that spot to the
	// cross. Neutral, not a type colour: the name is what says which it is.
	L.circleMarker( [ lat, lon ], {
		radius: 5,
		weight: 2,
		color: '#14160f',
		fillColor: '#fff',
		fillOpacity: 1,
		interactive: false
	} ).bindTooltip( name, {
		permanent: true,
		direction: 'right',
		offset: [ 6, 0 ],
		className: 'cpk-label',
		interactive: false
	} ).addTo( this.pins );
};

/**
 * The page's own coordinate: its type fill, with its name beside it, always
 * shown (DR-001: never a mark without a word). The white edge separates it
 * from imagery and from the neutral pins.
 *
 * @param {number} lat
 * @param {number} lon
 * @param {string} name
 * @param {string} color a resolved --t-type-* value
 */
PickerMap.prototype.setSubject = function ( lat, lon, name, color ) {
	if ( this.subject ) {
		this.pins.removeLayer( this.subject );
	}
	this.subject = this.L.circleMarker( [ lat, lon ], {
		radius: 8,
		weight: 2,
		color: '#fff',
		fillColor: color,
		fillOpacity: 1,
		interactive: false
	} ).bindTooltip( name, {
		permanent: true,
		direction: 'right',
		offset: [ 10, 0 ],
		className: 'cpk-label cpk-label--subject',
		interactive: false
	} ).addTo( this.pins );
};

PickerMap.prototype.setPicking = function ( on ) {
	this.picking = on;
};

/** @return {{lat:number, lon:number, zoom:number}} what is under the cross */
PickerMap.prototype.state = function () {
	const c = this.map.getCenter().wrap();
	return { lat: c.lat, lon: c.lng, zoom: this.map.getZoom() };
};

PickerMap.prototype.destroy = function () {
	if ( this.observer ) {
		this.observer.disconnect();
	}
	if ( this.map ) {
		this.map.remove();
	}
	this.map = null;
};

/**
 * Somewhere to start when nothing here has a coordinate: Nominatim, with the
 * park's name and place, then the place alone. Called at most twice per
 * dialog, within its usage policy. Resolves null if neither finds anything.
 *
 * @param {string} query "Name, Town, Region, Country"
 * @return {Promise<?Array>} [[s, w], [n, e]]
 */
function geocode( query ) {
	const tries = [ query ];
	const rest = String( query || '' ).split( ',' ).slice( 1 ).join( ',' ).trim();
	if ( rest ) {
		tries.push( rest );
	}
	function attempt( i ) {
		if ( i >= tries.length || !tries[ i ] ) {
			return Promise.resolve( null );
		}
		const url = 'https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1&q=' +
			encodeURIComponent( tries[ i ] );
		return fetch( url ).then( function ( r ) {
			return r.ok ? r.json() : [];
		} ).then( function ( hits ) {
			const bb = hits && hits[ 0 ] && hits[ 0 ].boundingbox;
			if ( !bb ) {
				return attempt( i + 1 );
			}
			return [ [ +bb[ 0 ], +bb[ 2 ] ], [ +bb[ 1 ], +bb[ 3 ] ] ];
		}, function () {
			return null;
		} );
	}
	return attempt( 0 );
}

module.exports = {
	ensureLeaflet: ensureLeaflet,
	PickerMap: PickerMap,
	geocode: geocode,
	waybackHistory: waybackHistory,
	areaKey: probeKey,
	motionOff: motionOff,
	MIN_ZOOM: MIN_ZOOM,
	// exposed for the harness
	tileAt: tileAt,
	imageryZoom: imageryZoom
};
