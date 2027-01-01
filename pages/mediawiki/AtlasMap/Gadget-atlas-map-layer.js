/*
 * atlas-map-layer.js
 *
 * Draws whichever tier the current zoom asks for. Owns the Leaflet map; the Vue
 * component owns the chrome around it and talks to this through a small surface
 * (setActive / setStatus / destroy) plus an onState callback.
 */
'use strict';

var tiers = require( './atlas-map-tiers.js' );
var apiLayer = require( './atlas-map-api.js' );
var chrome = require( './map-chrome.js' );

// The basemap, the theme watcher and the fullscreen toggle live in
// map-chrome.js -- the infobox map needs all three of them the same way.
var cssVar = chrome.cssVar;

// The collision box a map label occupies: two lines of --font-size-x-small at
// Leaflet's 1.5 line-height, plus a little slack. Raise this whenever
// .cp-atlas-label's type size changes, or labels start overlapping.
var LABEL_H = 38;
var BBOX_DEBOUNCE_MS = 250;

function AtlasMap( el, options ) {
	this.el = el;
	this.rootClass = 'cp-atlas';
	this.status = options.status || 'operating';
	this.active = { coaster: true, ride: true, slide: true };
	this.onState = options.onState || function () {};
	this.bounds = parseBounds( options.bounds );
	this.data = { country: null, park: null };
	this.bboxCache = {};
	this.bboxToken = 0;
	this.debounce = null;
	this.destroyed = false;
}

chrome.install( AtlasMap.prototype );

/** "s,w,n,e" to [ [ s, w ], [ n, e ] ], or null for anything else. */
function parseBounds( text ) {
	var n = String( text || '' ).split( ',' ).map( Number );
	if ( n.length !== 4 || n.some( isNaN ) ) { return null; }
	return [ [ n[ 0 ], n[ 1 ] ], [ n[ 2 ], n[ 3 ] ] ];
}

AtlasMap.prototype.readColors = function () {
	var el = this.el.closest( '.cp-atlas' ) || this.el;
	this.colors = {
		// The magnitude bubbles are chrome, so they take the brand accent; the
		// park dots are stroked in the ground colour to hold them apart from
		// the basemap. Both are Citizen's, and both re-read on a theme change.
		brand:   cssVar( el, '--color-progressive', '#5c7d1e' ),
		coaster: cssVar( el, '--cp-atlas-coaster', '#e73235' ),
		ride:    cssVar( el, '--cp-atlas-ride', '#f38f1a' ),
		slide:   cssVar( el, '--cp-atlas-slide', '#3b6db4' ),
		ground:  cssVar( el, '--color-surface-0', '#fff' ),
	};
};

AtlasMap.prototype.init = function () {
	var self = this;
	return apiLayer.ensureLeaflet().then( function ( L ) {
		if ( self.destroyed ) { return; }
		self.L = L;
		self.readColors();

		self.map = L.map( self.el, { worldCopyJump: true, minZoom: 2, maxZoom: 18 } );
		self.openView();
		self.applyTiles();
		self.watchBasemap();

		self.marks = L.layerGroup().addTo( self.map );
		self.labels = L.layerGroup().addTo( self.map );

		self.map.on( 'zoomend moveend resize', function () { self.render(); } );
		self.addFullscreenControl();

		// getBounds is degenerate until Leaflet knows the container size, and a
		// render before then draws an empty map -- which is what happens inside
		// a tab or a collapsed panel that gets its size late.
		self.map.whenReady( function () {
			self.map.invalidateSize();
			self.openView();
			self.render();
		} );
	} );
};

/**
 * The world, or the box it was given. A box opens no further out than the
 * park tier: a map opened on one country is asking which parks, and on a
 * phone the fit alone would land on that country's single bubble.
 */
AtlasMap.prototype.openView = function () {
	// A first view snaps; it is not a change for the reader to follow.
	var instant = { animate: false };
	if ( !this.bounds ) {
		this.map.setView( [ 30, 5 ], 2, instant );
		return;
	}
	var box = this.L.latLngBounds( this.bounds );
	this.map.setView( box.getCenter(),
		Math.max( this.map.getBoundsZoom( box ), tiers.COUNTRY_MAX_ZOOM + 1 ), instant );
};

AtlasMap.prototype.setActive = function ( active ) {
	this.active = active;
	this.closeMarkPopup();
	this.render();
};

AtlasMap.prototype.setStatus = function ( status ) {
	this.status = status;
	this.closeMarkPopup();
	this.data = { country: null, park: null };
	this.bboxCache = {};
	this.render();
};

AtlasMap.prototype.activeTypes = function () {
	var out = [];
	for ( var i = 0; i < tiers.KINDS.length; i++ ) {
		if ( this.active[ tiers.KINDS[ i ].key ] ) { out.push( tiers.KINDS[ i ].key ); }
	}
	return out;
};

AtlasMap.prototype.currentBounds = function () {
	var b = this.map.getBounds();
	return { s: b.getSouth(), n: b.getNorth(), w: b.getWest(), e: b.getEast() };
};

AtlasMap.prototype.render = function () {
	if ( this.destroyed || !this.map ) { return; }
	var tier = tiers.tierForZoom( this.map.getZoom() );
	// A card's mark is only drawn at its own tier. Within one, a redraw leaves
	// the card alone: opening it can pan the map, which redraws.
	if ( tier !== this.drawnTier ) {
		this.closeMarkPopup();
		this.drawnTier = tier;
	}
	if ( tier === 'attraction' ) {
		this.renderAttractions();
	} else {
		this.renderBubbles( tier );
	}
};

AtlasMap.prototype.ensureTier = function ( tier ) {
	var self = this;
	if ( this.data[ tier ] ) { return Promise.resolve( this.data[ tier ] ); }
	var fetch = tier === 'country' ?
		apiLayer.fetchCountries( this.status ) :
		apiLayer.fetchParks( this.status );
	return fetch.then( function ( rows ) {
		self.data[ tier ] = rows;
		return rows;
	} );
};

AtlasMap.prototype.renderBubbles = function ( tier ) {
	var self = this;
	this.onState( { loading: !this.data[ tier ], tier: tier } );
	this.ensureTier( tier ).then( function ( rows ) {
		if ( self.destroyed || tiers.tierForZoom( self.map.getZoom() ) !== tier ) { return; }
		self.drawBubbles( tier, rows );
	} ).catch( function ( err ) {
		self.onState( { loading: false, tier: tier, error: err.message } );
	} );
};

AtlasMap.prototype.drawBubbles = function ( tier, rows ) {
	var L = this.L;
	var self = this;
	this.marks.clearLayers();
	this.labels.clearLayers();

	var all = [];
	var peak = 0;
	for ( var i = 0; i < rows.length; i++ ) {
		var n = tiers.activeTotal( rows[ i ], this.active );
		if ( n > 0 ) {
			all.push( { row: rows[ i ], n: n } );
			if ( n > peak ) { peak = n; }
		}
	}

	// Only build marks for what is on screen: the park tier otherwise puts 1,629
	// nodes in the document to show the handful you can actually see.
	var bounds = this.map.getBounds().pad( 0.25 );
	var shown = all.filter( function ( d ) {
		return bounds.contains( [ d.row.y, d.row.x ] );
	} );

	var rad = tiers.radiusScale( peak, tier === 'country' ? 34 : 22, this.map.getZoom() );
	var nameOf = function ( r ) { return ( tier === 'country' ? r.c : r.d ) || r.c || r.d; };

	shown.forEach( function ( d ) {
		var mark = L.circleMarker( [ d.row.y, d.row.x ], {
			radius: rad( d.n ), color: self.colors.brand, weight: 1.5, opacity: 0.9,
			fillColor: self.colors.brand, fillOpacity: 0.3,
		} );
		var tip = self.tooltipHtml( nameOf( d.row ), tier === 'park' ? d.row.c : null, d.row, d.n );
		if ( tier === 'country' ) {
			// The Country value is its page's title, or redirects there (UK, USA, UAE).
			self.bindMark( mark, d.row.c, tip,
				self.tooltipHtml( nameOf( d.row ), null, d.row, d.n, d.row.c ) );
		} else {
			mark.bindTooltip( tip, { className: 'cp-map-tip', sticky: true } );
		}
		mark.addTo( self.marks );
	} );

	this.drawLabels( shown, rad, nameOf );

	var allOn = tiers.KINDS.every( function ( k ) { return self.active[ k.key ]; } );
	this.onState( {
		loading: false,
		tier: tier,
		visible: shown.length,
		total: shown.reduce( function ( s, d ) { return s + d.n; }, 0 ),
		grandTotal: allOn ? shown.reduce( function ( s, d ) {
			return s + ( typeof d.row.a === 'number' ? d.row.a : d.n );
		}, 0 ) : null,
		composition: tiers.composition( shown.map( function ( d ) { return d.row; } ), this.active ),
	} );
};

AtlasMap.prototype.drawLabels = function ( shown, rad, nameOf ) {
	var L = this.L;
	var self = this;
	var size = this.map.getSize();
	// A label costs as much attention as the mark it names, so only marks big
	// enough to be worth reading earn one. Most of the clutter was parks with a
	// single attraction, which are exactly the ones below this threshold.
	var limit = this.map.getZoom() >= 7 ? 18 : 10;
	var minRadius = 7;

	var occupied = shown.map( function ( d ) {
		var pt = self.map.latLngToContainerPoint( [ d.row.y, d.row.x ] );
		var rr = rad( d.n ) + 1;
		return { l: pt.x - rr, r: pt.x + rr, t: pt.y - rr, b: pt.y + rr, owner: d.row };
	} );

	var ordered = shown.slice().sort( function ( a, b ) { return b.n - a.n; } );
	var placed = 0;

	for ( var i = 0; i < ordered.length && placed < limit; i++ ) {
		var d = ordered[ i ];
		if ( rad( d.n ) < minRadius ) { break; }
		var pt = this.map.latLngToContainerPoint( [ d.row.y, d.row.x ] );
		var name = nameOf( d.row );
		var w = name.length * 6.7 + 8;
		var box = tiers.placeLabel( pt, rad( d.n ), size, w, LABEL_H, occupied, d.row );
		if ( !box ) { continue; }
		occupied.push( box );
		placed++;
		L.marker( [ d.row.y, d.row.x ], {
			interactive: false,
			icon: L.divIcon( {
				className: '',
				iconSize: [ 0, 0 ],
				html: '<div class="cp-atlas-label" style="transform:translate(' +
					Math.round( box.l - pt.x ) + 'px,' + Math.round( box.t - pt.y ) + 'px)">' +
					mw.html.escape( name ) +
					'<small>' + Number( d.n ).toLocaleString() + '</small></div>',
			} ),
		} ).addTo( this.labels );
	}
};

AtlasMap.prototype.renderAttractions = function () {
	var self = this;
	var snapped = tiers.snapBounds( this.currentBounds(), 0.25 );
	var types = this.activeTypes();
	var key = [ snapped.s, snapped.n, snapped.w, snapped.e, types.join( '+' ), this.status ].join( '|' );

	if ( this.bboxCache[ key ] ) {
		this.drawAttractions( this.bboxCache[ key ] );
		return;
	}

	this.onState( { loading: true, tier: 'attraction' } );
	if ( this.debounce ) { clearTimeout( this.debounce ); }
	var token = ++this.bboxToken;
	this.debounce = setTimeout( function () {
		apiLayer.fetchBbox( snapped, types, self.status ).then( function ( rows ) {
			// A pan that lands mid-flight makes this answer the wrong one.
			if ( self.destroyed || token !== self.bboxToken ) { return; }
			self.bboxCache[ key ] = rows;
			self.drawAttractions( rows );
		} ).catch( function ( err ) {
			if ( token !== self.bboxToken ) { return; }
			self.onState( { loading: false, tier: 'attraction', error: err.message } );
		} );
	}, BBOX_DEBOUNCE_MS );
};

AtlasMap.prototype.drawAttractions = function ( rows ) {
	var L = this.L;
	var self = this;
	this.marks.clearLayers();
	this.labels.clearLayers();

	var counts = { coaster: 0, ride: 0, slide: 0 };
	var drawn = 0;

	rows.forEach( function ( a ) {
		if ( !self.active[ a.t ] ) { return; }
		counts[ a.t ]++;
		drawn++;
		var meta = '<div class="meta">' + self.kindLabel( a.t ) +
			( a.k ? ' &middot; ' + mw.html.escape( a.k ) : '' ) + '</div>';
		self.bindMark(
			L.circleMarker( [ a.y, a.x ], {
				radius: 5, color: self.colors.ground, weight: 2,
				fillColor: self.colors[ a.t ], fillOpacity: 1,
			} ),
			a.p,
			chrome.titleHtml( a.p ) + meta,
			chrome.titleHtml( a.p, a.p ) + meta
		).addTo( self.marks );
	} );

	this.onState( {
		loading: false, tier: 'attraction', visible: drawn, total: drawn,
		composition: counts,
	} );
};

AtlasMap.prototype.kindLabel = function ( key ) {
	for ( var i = 0; i < tiers.KINDS.length; i++ ) {
		if ( tiers.KINDS[ i ].key === key ) { return tiers.KINDS[ i ].label; }
	}
	return key;
};

/*
 * The bubble can only ever size itself on attractions that carry a coordinate,
 * so a tooltip reading "669 attractions" for the UK is a claim about our
 * coverage dressed up as a claim about the UK -- 445 of its 2,465 operating
 * rides are mapped. Where a total is known and larger, it is shown alongside.
 * With a page, the name links to it: the card a tap opens.
 */
AtlasMap.prototype.tooltipHtml = function ( name, country, row, n, page ) {
	var self = this;
	var parts = tiers.KINDS.filter( function ( k ) {
		return self.active[ k.key ] && ( row[ k.key ] || row[ k.key + 'T' ] );
	} );
	var bar = parts.map( function ( k ) {
		return '<i style="background:' + self.colors[ k.key ] + ';flex:' + row[ k.key ] + '"></i>';
	} ).join( '' );
	// Named rows, never colour alone: the tooltip has to read without mapping a
	// swatch back to the filter chips.
	var list = parts.map( function ( k ) {
		var mapped = row[ k.key ] || 0;
		var all = row[ k.key + 'T' ];
		var value = ( typeof all === 'number' && all > mapped ) ?
			Number( mapped ).toLocaleString() +
				' <span class="of">of ' + Number( all ).toLocaleString() + '</span>' :
			Number( mapped ).toLocaleString();
		return '<div class="row"><i style="background:' + self.colors[ k.key ] + '"></i>' +
			'<span class="nm">' + ( all === 1 ? k.label : k.plural ) + '</span>' +
			'<b>' + value + '</b></div>';
	} ).join( '' );

	// The active filter changes what is on screen, so only claim a total when
	// every type is showing -- otherwise "162 of 2,875" compares two different
	// questions.
	var allOn = tiers.KINDS.every( function ( k ) { return self.active[ k.key ]; } );
	var headline;
	if ( allOn && typeof row.a === 'number' && row.a > n ) {
		headline = Number( n ).toLocaleString() + ' of ' +
			Number( row.a ).toLocaleString() + ' attractions mapped';
	} else {
		headline = Number( n ).toLocaleString() +
			' attraction' + ( n === 1 ? '' : 's' ) + ' mapped';
	}

	return chrome.titleHtml( name, page ) +
		( country ? '<div class="meta">' + mw.html.escape( country ) + '</div>' : '' ) +
		'<div class="meta">' + headline + '</div>' +
		'<div class="cp-atlas-bar">' + bar + '</div>' +
		'<div class="cp-atlas-tally">' + list + '</div>';
};

AtlasMap.prototype.destroy = function () {
	this.destroyed = true;
	if ( this.debounce ) { clearTimeout( this.debounce ); }
	this.teardownChrome();
	if ( this.map ) { this.map.remove(); }
};

module.exports = AtlasMap;
