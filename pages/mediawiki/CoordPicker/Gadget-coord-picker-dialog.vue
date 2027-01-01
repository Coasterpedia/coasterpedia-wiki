<template>
	<cdx-dialog
		class="cpk-dialog"
		:open="isOpen"
		:title="title"
		:subtitle="subtitle"
		close-button-label="Close"
		:use-close-button="true"
		:primary-action="primaryAction"
		:default-action="defaultAction"
		@primary="onPrimary"
		@default="onDefault"
		@update:open="onToggle"
	>
		<p v-if="mode === 'place'" class="cpk-intro">
			Drag the map until the cross is on {{ aim }}. You can also click the spot.
		</p>

		<cdx-message v-if="savedName" type="success" :inline="true" class="cpk-message">
			Saved {{ savedName }}.
		</cdx-message>
		<cdx-message v-else-if="error" type="error" class="cpk-message">{{ error }}</cdx-message>
		<cdx-message v-else-if="mode === 'place' && pageState === 'blocked'" type="warning" class="cpk-message">
			{{ blockedText }} Place it here anyway, then copy the numbers under the map into
			its latitude and longitude in the editor.
		</cdx-message>
		<cdx-message v-else-if="mode === 'place' && existing" type="warning" class="cpk-message">
			{{ subject.name }} already has coordinates ({{ existing.lat }}, {{ existing.lon }}).
			Saving replaces them.
		</cdx-message>

		<div class="cpk-stage">
			<div ref="mapEl" class="cpk-map"></div>
			<svg v-if="mode === 'place'" class="cpk-cross" viewBox="0 0 40 40" aria-hidden="true">
				<path class="cpk-cross__halo" d="M20 3v11M20 26v11M3 20h11M26 20h11"></path>
				<path class="cpk-cross__line" d="M20 3v11M20 26v11M3 20h11M26 20h11"></path>
				<circle class="cpk-cross__dot" cx="20" cy="20" r="1.75"></circle>
			</svg>
			<div class="t-segmented t-segmented--on-image cpk-basemap" role="group" aria-label="Basemap">
				<button
					v-for="b in BASEMAPS"
					:key="b.value"
					type="button"
					class="t-segmented__option"
					:aria-pressed="basemap === b.value ? 'true' : 'false'"
					@click="setBasemap( b.value )"
				>{{ b.label }}</button>
			</div>
		</div>

		<div
			v-if="basemap === 'historic'"
			class="cpk-history"
			:class="{ 'cpk-history--busy': historyBusy, 'cpk-history--dim': historyDim }"
			:aria-busy="historyBusy ? 'true' : null"
		>
			<span v-if="historyState === 'none'" class="cpk-history__note">
				The archive has nothing here older than the satellite view.
			</span>
			<span v-else-if="historyState === 'error'" class="cpk-history__note">
				The imagery archive couldn’t be reached. Try again later.
			</span>
			<template v-else>
				<span class="cpk-history__label">Imagery from</span>
				<cdx-select
					v-model:selected="releaseValue"
					:menu-items="historyItems"
					:disabled="historyState !== 'ready'"
					default-label="Loading…"
					class="cpk-history__select"
				></cdx-select>
				<cdx-button weight="quiet" :disabled="!canStep( 1 )" @click="step( 1 )">Older</cdx-button>
				<cdx-button weight="quiet" :disabled="!canStep( -1 )" @click="step( -1 )">Newer</cdx-button>
			</template>
		</div>

		<p class="cpk-readout">
			<span v-if="coords" class="cpk-coords">{{ coords }}</span>
			<cdx-button
				v-if="mode === 'view' && coords"
				weight="quiet"
				class="cpk-copy"
				@click="copy"
			>{{ copied ? 'Copied' : 'Copy' }}</cdx-button>
			<span class="cpk-readout__hint" aria-live="polite">{{ readoutHint }}</span>
		</p>

		<div v-if="mode === 'view'" class="cpk-links">
			<span class="cpk-links__label">Open in</span>
			<ul class="cpk-links__list">
				<li v-for="l in links" :key="l.label">
					<a :href="l.href" target="_blank" rel="noopener">{{ l.label }}</a>
				</li>
			</ul>
		</div>
	</cdx-dialog>
</template>

<script>
// One dialog, opened two ways.
//
// From a coordinate in an infobox (entry 'chip'): a map of where the page says
// the thing is, with links out to other maps. An editor can switch to placing
// ("Move the pin") and save a corrected coordinate.
//
// From a park's "missing coordinates" list (entry 'gaps'): straight to placing,
// one attraction at a time. After a save it offers the next unplaced row, so a
// park's whole list can be worked through without closing it. An attraction's
// own Add coordinates is the same entry with a list of one.
//
// Placing is always the same: the map moves under a fixed cross, and Save
// writes coord_lat / coord_long through mw.Api#edit, which re-reads the page
// and applies the change to that revision, so an edit made since the dialog
// opened is kept.
const { defineComponent, ref, computed, nextTick } = require( 'vue' );
const { CdxDialog, CdxMessage, CdxButton, CdxSelect } = require( '@wikimedia/codex' );
const cpw = require( './coord-picker-wikitext.js' );
const mapMod = require( './coord-picker-map.js' );
const { useHistoricImagery } = require( './coord-picker-history.js' );

const api = new mw.Api();

// Stamped on every save once Special:Tags defines it; see saveParams().
const TAG = 'coordpicker';

// Where the map opens when nothing here has a coordinate and the search finds
// nothing either: the whole world, and the reader zooms in.
const WORLD = { center: [ 20, 0 ], zoom: 2 };

// The point the wiki records for each kind of thing.
function aimFor( kind, name ) {
	switch ( kind ) {
		case 'coaster': return 'the station of ' + name;
		case 'ride': return 'the centre of ' + name + ', or its station if it runs on a track';
		case 'slide': return 'the start of ' + name + ', where riders set off';
		default: return name;
	}
}

function typeColor( kind ) {
	const v = getComputedStyle( document.documentElement )
		.getPropertyValue( '--t-type-' + ( kind || 'ride' ) ).trim();
	return v || '#72777d';
}

// Whether the tag exists, learned once per page view. Tagging with a name
// Special:Tags doesn't define rejects the whole edit, so unknown means no tag.
let tagReady = null;

module.exports = exports = defineComponent( {
	name: 'CoordPickerDialog',
	components: { CdxDialog, CdxMessage, CdxButton, CdxSelect },

	setup() {
		const isOpen = ref( false );
		const mapEl = ref( null );
		const mapReady = ref( false );
		const h = useHistoricImagery( function () { return pm; } );
		const basemap = h.basemap;

		const entry = ref( 'gaps' ); // gaps | chip
		const mode = ref( 'place' ); // view | place

		// gaps
		const park = ref( { page: '', name: '' } );
		const rows = ref( [] );
		const index = ref( 0 );
		const row = computed( function () { return rows.value[ index.value ] || null; } );
		// chip: { page, name, subtitle, kind, lat, lon, canEdit }
		const chip = ref( null );

		const subject = computed( function () {
			return entry.value === 'chip' ? chip.value : row.value;
		} );

		const pageState = ref( 'reading' ); // reading | ok | blocked
		const blockedReason = ref( '' );
		const existing = ref( null ); // { lat, lon } as written, or null
		const saving = ref( false );
		const savedName = ref( '' );
		const error = ref( '' );
		const copied = ref( false );

		// What is under the cross, and where the map stood when placing began.
		const cur = ref( null );
		const baseline = ref( null );

		let ctx = null;
		let pm = null;
		let lastView = null;
		let lastViewKey = '';
		let readSeq = 0;
		let openSeq = 0;
		let changed = false;

		const nextIndex = computed( function () {
			if ( entry.value !== 'gaps' ) { return -1; }
			const n = rows.value.length;
			for ( let k = 1; k < n; k++ ) {
				const i = ( index.value + k ) % n;
				if ( !rows.value[ i ].done ) { return i; }
			}
			return -1;
		} );

		const moved = computed( function () {
			const c = cur.value;
			const b = baseline.value;
			return !!( c && b ) &&
				( Math.abs( c.lat - b.lat ) > 1e-7 || Math.abs( c.lon - b.lon ) > 1e-7 );
		} );
		const closeEnough = computed( function () {
			return !!cur.value && cur.value.zoom >= mapMod.MIN_ZOOM;
		} );

		const canSave = computed( function () {
			return mode.value === 'place' && mapReady.value && pageState.value === 'ok' &&
				moved.value && closeEnough.value && !saving.value;
		} );

		const title = computed( function () {
			const s = subject.value;
			if ( !s ) { return ''; }
			if ( entry.value === 'chip' ) {
				return mode.value === 'place' ? 'Move ' + s.name : s.name;
			}
			return 'Place ' + s.name;
		} );
		const subtitle = computed( function () {
			const s = subject.value;
			if ( !s ) { return ''; }
			if ( entry.value === 'chip' ) { return s.subtitle || ''; }
			return s.kind === 'park' ? 'Park' : s.word + ' at ' + park.value.name;
		} );
		const aim = computed( function () {
			return subject.value ? aimFor( subject.value.kind, subject.value.name ) : '';
		} );

		const coords = computed( function () {
			if ( mode.value === 'view' ) {
				return chip.value ?
					cpw.formatCoord( chip.value.lat ) + ', ' + cpw.formatCoord( chip.value.lon ) : '';
			}
			return cur.value ?
				cpw.formatCoord( cur.value.lat ) + ', ' + cpw.formatCoord( cur.value.lon ) : '';
		} );

		const readoutHint = computed( function () {
			if ( !mapReady.value ) { return 'Loading the map…'; }
			if ( mode.value === 'view' || savedName.value ) { return ''; }
			if ( !closeEnough.value ) { return 'Zoom in closer to place it.'; }
			if ( !moved.value ) { return 'Move the map to put the cross on it.'; }
			return '';
		} );

		const blockedText = computed( function () {
			const name = subject.value ? subject.value.name : 'This page';
			switch ( blockedReason.value ) {
				case 'several':
					return entry.value === 'chip' ?
						'Two infoboxes on ' + name + ' have these coordinates, and this tool can’t tell which one to change.' :
						name + ' has more than one infobox, and this tool can’t tell which one to add them to.';
				case 'changed':
					return 'Someone changed ' + name + '’s coordinates after this page loaded. Reload it to see them.';
				case 'missing':
					return name + ' doesn’t have a page yet.';
				default:
					return 'We couldn’t find an infobox on ' + name + ' to add them to.';
			}
		} );

		const editUrl = computed( function () {
			return subject.value ? mw.util.getUrl( subject.value.page, { action: 'edit' } ) : '';
		} );

		// Out to other maps, from the page's coordinate. GeoHack is last: it is
		// where the coordinate used to go, and it lists everything else.
		const links = computed( function () {
			const c = chip.value;
			if ( !c ) { return []; }
			const lat = cpw.formatCoord( c.lat );
			const lon = cpw.formatCoord( c.lon );
			const geohack = Math.abs( c.lat ) + '_' + ( c.lat < 0 ? 'S' : 'N' ) + '_' +
				Math.abs( c.lon ) + '_' + ( c.lon < 0 ? 'W' : 'E' ) + '_';
			return [
				{ label: 'Google Maps', href: 'https://www.google.com/maps/search/?api=1&query=' + lat + ',' + lon },
				{ label: 'Apple Maps', href: 'https://maps.apple.com/?ll=' + lat + ',' + lon +
					'&q=' + encodeURIComponent( c.name ) },
				{ label: 'OpenStreetMap', href: 'https://www.openstreetmap.org/?mlat=' + lat + '&mlon=' + lon +
					'#map=18/' + lat + '/' + lon },
				{ label: 'More map services', href: 'https://geohack.toolforge.org/geohack.php?pagename=' +
					encodeURIComponent( c.page ) + '&params=' + geohack }
			];
		} );

		const primaryAction = computed( function () {
			if ( entry.value === 'chip' && mode.value === 'view' ) { return null; }
			if ( savedName.value ) {
				return nextIndex.value === -1 ?
					{ label: 'Done', actionType: 'progressive' } :
					{ label: 'Place ' + rows.value[ nextIndex.value ].name, actionType: 'progressive' };
			}
			if ( pageState.value === 'blocked' ) {
				return { label: 'Open the editor', actionType: 'progressive' };
			}
			return {
				label: saving.value ? 'Saving…' : ( existing.value ? 'Replace coordinates' : 'Save' ),
				actionType: 'progressive',
				disabled: !canSave.value
			};
		} );
		const defaultAction = computed( function () {
			if ( entry.value === 'chip' && mode.value === 'view' ) {
				return chip.value && chip.value.canEdit ? { label: 'Move the pin' } : null;
			}
			if ( savedName.value && nextIndex.value === -1 ) { return null; }
			return { label: savedName.value ? 'Done' : 'Cancel', disabled: saving.value };
		} );

		function updateCur() {
			if ( pm && pm.map ) {
				cur.value = pm.state();
				h.onMapChange();
			}
		}

		// Read the page before the reader spends any effort on it: whether this
		// tool can write it, and (from the gap list) whether it has coordinates
		// the cached list doesn't know about. The tag check rides along.
		function preflight() {
			const s = subject.value;
			const seq = ++readSeq;
			pageState.value = 'reading';
			blockedReason.value = '';
			existing.value = null;
			const params = {
				action: 'query',
				prop: 'revisions',
				rvprop: 'content',
				rvslots: 'main',
				titles: s.page,
				formatversion: 2
			};
			if ( tagReady === null ) {
				Object.assign( params, { list: 'tags', tglimit: 'max', tgprop: 'defined|active' } );
			}
			api.get( params ).then( function ( data ) {
				if ( data.query && data.query.tags ) {
					tagReady = data.query.tags.some( function ( t ) {
						return t.name === TAG && t.defined && t.active;
					} );
				}
				if ( seq !== readSeq ) { return; }
				const page = data.query && data.query.pages && data.query.pages[ 0 ];
				if ( !page || page.missing || !page.revisions ) {
					pageState.value = 'blocked';
					blockedReason.value = 'missing';
					return;
				}
				const found = find( page.revisions[ 0 ].slots.main.content );
				if ( found.error ) {
					pageState.value = 'blocked';
					blockedReason.value = found.error;
					return;
				}
				existing.value = entry.value === 'gaps' && ( found.lat || found.lon ) ?
					{ lat: found.lat, lon: found.lon } : null;
				pageState.value = 'ok';
			}, function () {
				// Unread is not unwritable: the save reads the page again anyway.
				if ( seq === readSeq ) { pageState.value = 'ok'; }
			} );
		}

		// The infobox to write: by what the gap row says it is, or by the
		// coordinate the reader clicked.
		function find( text ) {
			const s = subject.value;
			return entry.value === 'chip' ?
				cpw.locateByCoord( text, s.lat, s.lon ) :
				cpw.locate( text, { kind: s.kind, park: park.value.page } );
		}

		function startView( p ) {
			if ( p.chip ) {
				return Promise.resolve( {
					center: [ p.chip.lat, p.chip.lon ],
					zoom: p.chip.kind === 'park' ? 16 : mapMod.MIN_ZOOM
				} );
			}
			if ( lastView && lastViewKey === p.park.page ) { return Promise.resolve( lastView ); }
			if ( p.center ) {
				return Promise.resolve( { center: p.center, zoom: mapMod.MIN_ZOOM } );
			}
			return mapMod.geocode( p.query ).then( function ( bounds ) {
				return bounds ? { bounds: bounds } : WORLD;
			} );
		}

		function buildMap( L, view, seq ) {
			// A close and reopen before Leaflet arrived leaves two of these in
			// flight; only the latest may build.
			if ( seq !== openSeq || pm || !isOpen.value || !mapEl.value ) { return; }
			pm = new mapMod.PickerMap( mapEl.value, { onChange: updateCur, picking: mode.value === 'place' } );
			pm.init( L, view, basemap.value );
			h.onMapBuilt();
			( ctx.placed || [] ).forEach( function ( p ) { pm.addPin( p[ 0 ], p[ 1 ], p[ 2 ] ); } );
			( ctx.savedPins || [] ).forEach( function ( p ) { pm.addPin( p[ 0 ], p[ 1 ], p[ 2 ] ); } );
			if ( chip.value ) {
				pm.setSubject( chip.value.lat, chip.value.lon, chip.value.name, typeColor( chip.value.kind ) );
			}
			mapReady.value = true;
			updateCur();
			baseline.value = cur.value;
		}

		/**
		 * @param {Object} payload  gaps: { park, center, query, placed, savedPins,
		 *   rows, index, onSaved( page, lat, lon ), ready?, purge? }; chip: { chip:
		 *   { page, name, subtitle, kind, lat, lon, canEdit }, purge, onSaved( lat, lon ) }.
		 *   ready: a promise that fills in center / placed / query; the map waits for it.
		 */
		function open( payload ) {
			// Opened again without closing (a second link, or a script): the old
			// map goes, or the new one would never build.
			if ( pm ) {
				pm.destroy();
				pm = null;
			}
			ctx = payload;
			ctx.savedPins = ctx.savedPins || [];
			if ( payload.chip ) {
				entry.value = 'chip';
				mode.value = 'view';
				chip.value = Object.assign( {}, payload.chip );
				rows.value = [];
			} else {
				entry.value = 'gaps';
				mode.value = 'place';
				chip.value = null;
				park.value = payload.park;
				rows.value = payload.rows.map( function ( r ) { return Object.assign( {}, r ); } );
				index.value = payload.index;
			}
			savedName.value = '';
			error.value = '';
			saving.value = false;
			copied.value = false;
			mapReady.value = false;
			cur.value = null;
			baseline.value = null;
			isOpen.value = true;
			if ( mode.value === 'place' ) { preflight(); }

			const seq = ++openSeq;
			const view = Promise.resolve( payload.ready ).then( function () { return startView( payload ); } );
			Promise.all( [ mapMod.ensureLeaflet(), view ] ).then( function ( res ) {
				return nextTick().then( function () { buildMap( res[ 0 ], res[ 1 ], seq ); } );
			}, function () {
				if ( seq === openSeq ) {
					error.value = 'The map couldn’t load. Check your connection, or edit the page by hand.';
				}
			} );
		}

		function close() {
			openSeq++;
			if ( pm ) {
				if ( entry.value === 'gaps' && pm.map ) {
					lastView = { center: pm.map.getCenter(), zoom: pm.map.getZoom() };
					lastViewKey = park.value.page;
				}
				pm.destroy();
				pm = null;
			}
			mapReady.value = false;
			isOpen.value = false;
			// The park's own count and map are parse-time; re-parse it so the
			// next reader sees these saves. The page open now is updated in place.
			const purge = entry.value === 'gaps' ? ( ctx.purge || park.value.page ) : ctx && ctx.purge;
			if ( changed && purge ) {
				api.post( { action: 'purge', titles: purge } );
			}
			changed = false;
		}

		function enterPlace() {
			mode.value = 'place';
			savedName.value = '';
			error.value = '';
			if ( pm ) { pm.setPicking( true ); }
			updateCur();
			baseline.value = cur.value;
			preflight();
		}

		function leavePlace() {
			mode.value = 'view';
			error.value = '';
			if ( pm ) { pm.setPicking( false ); }
		}

		function errorText( code, data ) {
			const name = subject.value.name;
			if ( code === 'editconflict' ) {
				return 'Someone else saved ' + name + ' just now. Try again.';
			}
			if ( code === 'assertuserfailed' || code === 'assertnameduserfailed' ) {
				return 'You’ve been signed out. Sign in again in another tab, then try again.';
			}
			const info = data && data.error && data.error.info;
			return 'Couldn’t save ' + name + ( info ? ': ' + info : '.' );
		}

		function save() {
			const s = subject.value;
			const at = pm.state();
			saving.value = true;
			error.value = '';
			api.edit( s.page, function ( rev ) {
				const found = find( rev.content );
				if ( found.error ) {
					return $.Deferred().reject( 'cpk-' + found.error ).promise();
				}
				// Which imagery it was placed on, so a pin set on a demolished
				// park's last photo isn't later "corrected" against today's.
				const on = h.imageryPhrase();
				let summary;
				if ( entry.value === 'chip' ) {
					summary = 'Moved coordinates on ' + on;
				} else {
					summary = ( found.lat || found.lon ? 'Replaced' : 'Added' ) +
						' coordinates, placed on ' + on + ' from [[' + park.value.page + ']]';
				}
				const params = {
					text: cpw.apply( rev.content, found, at.lat, at.lon ),
					summary: summary,
					assert: 'user'
				};
				if ( tagReady ) { params.tags = TAG; }
				return params;
			// One then() with both handlers: jQuery passes only the first argument
			// through a chained rejection, and the API's error info is the second.
			} ).then( function ( res ) {
				saving.value = false;
				const result = res && res.edit ? res.edit : res;
				if ( !result || result.result !== 'Success' ) {
					error.value = errorText( 'failure', { error: { info: result && result.info } } );
					return;
				}
				changed = true;
				if ( entry.value === 'chip' ) {
					chip.value = Object.assign( {}, chip.value, { lat: at.lat, lon: at.lon } );
					if ( pm && pm.map ) {
						pm.setSubject( at.lat, at.lon, s.name, typeColor( s.kind ) );
					}
					leavePlace();
					savedName.value = s.name;
					ctx.onSaved( at.lat, at.lon );
					return;
				}
				s.done = true;
				savedName.value = s.name;
				const pin = [ s.name, at.lat, at.lon ];
				ctx.savedPins.push( pin );
				if ( pm && pm.map ) { pm.addPin( pin[ 0 ], pin[ 1 ], pin[ 2 ] ); }
				ctx.onSaved( s.page, at.lat, at.lon );
			}, function ( code, data ) {
				saving.value = false;
				if ( typeof code === 'string' && code.indexOf( 'cpk-' ) === 0 ) {
					pageState.value = 'blocked';
					blockedReason.value = code.slice( 4 );
					return;
				}
				error.value = errorText( code, data );
			} );
		}

		// Same park, so the map stays where it is; the cross has to move again
		// before the next one can be saved.
		function goNext() {
			index.value = nextIndex.value;
			savedName.value = '';
			error.value = '';
			baseline.value = cur.value;
			preflight();
		}

		function onPrimary() {
			if ( savedName.value && entry.value === 'gaps' ) {
				if ( nextIndex.value === -1 ) { close(); } else { goNext(); }
				return;
			}
			if ( pageState.value === 'blocked' ) {
				window.open( editUrl.value, '_blank' );
				return;
			}
			if ( canSave.value ) { save(); }
		}

		function onDefault() {
			if ( entry.value === 'chip' ) {
				if ( mode.value === 'place' ) {
					if ( !saving.value ) { leavePlace(); }
				} else if ( chip.value.canEdit ) {
					enterPlace();
				}
				return;
			}
			close();
		}

		function onToggle( value ) {
			if ( !value && !saving.value ) { close(); }
		}

		function copy() {
			const text = coords.value;
			const done = function () {
				copied.value = true;
				setTimeout( function () { copied.value = false; }, 2000 );
			};
			if ( navigator.clipboard && navigator.clipboard.writeText ) {
				navigator.clipboard.writeText( text ).then( done, function () {} );
			}
		}

		return Object.assign( h, {
			isOpen, mapEl, mode, subject, pageState, existing, savedName, error, copied,
			title, subtitle, aim, coords, readoutHint, blockedText, links, primaryAction, defaultAction,
			open, onPrimary, onDefault, onToggle, copy
		} );
	}
} );
</script>
