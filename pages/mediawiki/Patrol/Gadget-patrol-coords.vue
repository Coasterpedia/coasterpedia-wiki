<template>
	<div class="pt-coords">
		<div class="pt-coords__head">
			<span class="pt-label">Coordinates</span>
			<div v-if="points.length && !error" class="t-segmented" role="group" aria-label="Map style">
				<button
					v-for="b in BASEMAPS"
					:key="b.key"
					type="button"
					class="t-segmented__option"
					:aria-pressed="basemap === b.key ? 'true' : 'false'"
					@click="setBasemap( b.key )"
				>{{ b.label }}</button>
			</div>
		</div>
		<ul class="pt-list">
			<li v-for="r in rows" :key="r.key" class="pt-coords__row">
				<span v-if="labelled" class="pt-coords__where">{{ where( r ) }}</span>
				<span>{{ line( r ) }}</span>
				<button v-if="placed.length > 1 && focus !== r.key && ( r.before || r.after )" type="button" class="pt-linkbtn" @click="show( r )">Show on map</button>
			</li>
		</ul>
		<div v-if="points.length && !error" ref="map" class="pt-coords__map"></div>
		<p v-if="error" class="pt-hint">{{ error }}</p>
	</div>
</template>

<script>
// Where a change put a coordinate, on a map. The old spot is a neutral pin, the
// new one the infobox's type fill, each named, with a line between them when it
// moved. A wrong coordinate is usually obvious once it is on imagery.
const { defineComponent } = require( 'vue' );
const core = require( './patrol-core.js' );
const pickerMap = require( './coord-picker-map.js' );

module.exports = exports = defineComponent( {
	name: 'PatrolCoords',
	props: {
		rows: { type: Array, required: true }
	},
	data: function () {
		return {
			BASEMAPS: [ { key: 'satellite', label: 'Satellite' }, { key: 'map', label: 'Map' } ],
			basemap: 'satellite',
			// The row the map is fitted to. Locations can be a country apart, so
			// the map shows one at a time rather than zooming out to hold them all.
			focus: '',
			error: ''
		};
	},
	computed: {
		// One row about the article's own location needs no label of its own.
		labelled: function () {
			return this.rows.length > 1 || this.rows.some( function ( r ) { return r.past; } );
		},
		placed: function () {
			return this.rows.filter( function ( r ) { return r.before || r.after; } );
		},
		points: function () {
			const out = [];
			this.rows.forEach( function ( r ) {
				if ( r.before ) {
					out.push( r.before );
				}
				if ( r.after ) {
					out.push( r.after );
				}
			} );
			return out;
		}
	},
	created: function () {
		this.focus = this.placed.length ? this.placed[ 0 ].key : '';
	},
	mounted: function () {
		if ( !this.points.length ) {
			return;
		}
		const self = this;
		pickerMap.ensureLeaflet().then( function ( L ) {
			if ( !self.$refs.map ) {
				return;
			}
			self.draw( L );
		}, function () {
			self.error = 'Couldn\'t load the map. The coordinates are above.';
		} );
	},
	beforeUnmount: function () {
		if ( this.pm ) {
			this.pm.destroy();
		}
	},
	methods: {
		where: function ( r ) {
			return r.past ? 'Past location' + ( r.park ? ' at ' + r.park : '' ) : 'Current location';
		},
		line: function ( r ) {
			const unread = function ( text ) {
				return '“' + text + '”, which isn\'t a coordinate the map can read';
			};
			if ( r.kind === 'added' ) {
				return 'Added ' + ( r.after ? r.afterText : unread( r.afterText ) ) + '.';
			}
			if ( r.kind === 'removed' ) {
				return 'Removed ' + ( r.before ? r.beforeText : unread( r.beforeText ) ) + '.';
			}
			if ( r.metres !== null ) {
				return 'Moved ' + core.distanceLabel( r.metres ) + ', from ' + r.beforeText + ' to ' + r.afterText + '.';
			}
			return 'Changed from ' + ( r.before ? r.beforeText : unread( r.beforeText ) ) + ' to ' +
				( r.after ? r.afterText : unread( r.afterText ) ) + '.';
		},
		pinName: function ( r, when ) {
			return this.labelled ? when + ', ' + this.where( r ).charAt( 0 ).toLowerCase() + this.where( r ).slice( 1 ) : when;
		},
		draw: function ( L ) {
			const self = this;
			const first = this.points[ 0 ];
			const pm = this.pm = new pickerMap.PickerMap( this.$refs.map, { onChange: function () {}, picking: false } );
			pm.init( L, { center: [ first.lat, first.lon ], zoom: 17 }, this.basemap );
			const fills = getComputedStyle( document.documentElement );
			this.rows.forEach( function ( r ) {
				if ( r.before && r.after ) {
					L.polyline( [ [ r.before.lat, r.before.lon ], [ r.after.lat, r.after.lon ] ], {
						className: 'pt-coords__route', color: '#fff', weight: 2, dashArray: '4 4', interactive: false
					} ).addTo( pm.pins );
				}
				if ( r.before ) {
					self.pin( L, r.before, self.pinName( r, r.kind === 'removed' ? 'Removed' : 'Before' ), { radius: 6, color: '#14160f', fillColor: '#fff' } );
				}
				if ( r.after ) {
					self.pin( L, r.after, self.pinName( r, r.before ? 'After' : 'Added' ), {
						radius: 8, color: '#fff', fillColor: fills.getPropertyValue( '--t-type-' + r.type ).trim()
					} );
				}
			} );
			this.show( this.placed[ 0 ], true );
			// Fitted before layout, the map is 0×0 and lands on maxZoom; fit
			// again when PickerMap's ResizeObserver first gives it a size.
			pm.map.once( 'resize', function () {
				self.show( self.rows.filter( function ( r ) { return r.key === self.focus; } )[ 0 ], true );
			} );
		},
		// First paint and a resize snap; a reader's click pans, so they see where it went.
		show: function ( r, snap ) {
			this.focus = r.key;
			if ( !this.pm ) {
				return;
			}
			const pts = [ r.before, r.after ].filter( Boolean ).map( function ( p ) { return [ p.lat, p.lon ]; } );
			const still = snap || pickerMap.motionOff();
			if ( pts.length === 1 ) {
				this.pm.map.setView( pts[ 0 ], 17, { animate: !still } );
			} else {
				this.pm.map.fitBounds( pts, { padding: [ 48, 48 ], maxZoom: 18, animate: !still } );
			}
		},
		// Every pin names itself at every zoom: never a mark without a word.
		pin: function ( L, p, name, style ) {
			L.circleMarker( [ p.lat, p.lon ], Object.assign( { weight: 2, fillOpacity: 1, interactive: false }, style ) )
				.bindTooltip( name, { permanent: true, direction: 'right', offset: [ style.radius + 2, 0 ], className: 'pt-coords__label', interactive: false } )
				.addTo( this.pm.pins );
		},
		setBasemap: function ( key ) {
			this.basemap = key;
			// By hand: a class binding would overwrite the classes Leaflet puts on the element.
			if ( this.$refs.map ) {
				this.$refs.map.classList.toggle( 'pt-coords__map--light', key === 'map' );
			}
			if ( this.pm ) {
				this.pm.setBasemap( key );
			}
		}
	}
} );
</script>
