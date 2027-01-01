<template>
	<div class="iw-stage iw-stage--details">
		<p v-if="!files.length" class="iw-stage__todo">No photos.</p>

		<template v-else>
			<div class="iw-stage__head">
				<h2 class="iw-stage__title">Details</h2>
				<p class="iw-stage__sub">Everything here is optional, and we've filled in what we could. There's one block per photo.</p>
				<!-- In-place runs never showed a Subject step, so this is the one
				     place the assumption they were built on is stated out loud —
				     and the only way back out of it. Quiet by design: it is right
				     nearly always, and it should not read as a question. -->
				<p v-if="subjectLabel" class="iw-details__subject">
					Filing {{ files.length > 1 ? 'these' : 'this' }} under <strong>{{ subjectLabel }}</strong>.
					<button type="button" class="iw-linkbtn" @click="$emit( 'reveal-subject' )">
						{{ allLogos ? 'Not the logo of ' + subjectLabel + '?' : 'Not a photo of ' + subjectLabel + '?' }}
					</button>
				</p>
			</div>

			<!-- Relocated ride: which of its parks were these taken at? Shown only
			     when there is a genuine choice. Batch-level and defaulted to the
			     current location — a single drop is one visit, so the common case
			     is zero clicks; an old photo is one. Images.Park is filed from this
			     and never re-tagged, so it is the difference between a photo landing
			     in the right location group and the wrong one.
			     The wizard's option list, not t-segmented: six long park names
			     wrapped a pill track into a four-line blob. -->
			<div v-if="showLocations" class="iw-details__locations">
				<p class="iw-details__locations-label">Where {{ files.length > 1 ? 'were these' : 'was this' }} taken?</p>
				<div class="iw-optionlist" role="group" aria-label="Location">
					<image-wizard-option
						v-for="( loc, i ) in locations"
						:key="i"
						:label="locationLabel( loc )"
						:description="locationEra( loc )"
						:selected="i === selectedLocation"
						@select="selectLocation( i )"
					></image-wizard-option>
				</div>
			</div>

			<!-- Conflict summary: the whole batch may be 100+ rows, so name every
			     clashing title up front and let the user jump straight to it. -->
			<cdx-message v-if="conflicts.length" type="error" class="iw-details__conflicts">
				<strong>{{ conflicts.length }} title{{ conflicts.length > 1 ? 's need' : ' needs' }} a unique name before publishing.</strong>
				<ul class="iw-details__conflictlist">
					<li v-for="c in conflicts" :key="c.id">
						<a href="#" @click.prevent="jumpTo( c.id )">
							Photo {{ indexOf( c.id ) }}{{ titleOf( c.id ) ? ' — “' + titleOf( c.id ) + '”' : '' }}
						</a>
						<span class="iw-details__conflictwhy">{{ reasonText( c.reason ) }}</span>
					</li>
				</ul>
			</cdx-message>

			<div class="iw-details-list">
				<photo-row
					v-for="f in files"
					:key="f.id"
					:id="rowDomId( f.id )"
					:photo="f"
					:class="{ 'iw-photorow--error': conflictOf( f.id ) }"
				>
					<!-- Dropping a bad photo here, so nobody goes Back for it. The
					     last photo has no Remove: closing the wizard does that. -->
					<template v-if="files.length > 1" #media>
						<cdx-button
							weight="quiet"
							action="destructive"
							class="iw-photorow__remove"
							:disabled="checking"
							:aria-label="'Remove photo ' + indexOf( f.id ) + ' from the upload'"
							@click="$emit( 'remove', [ f.id ] )"
						><cdx-icon :icon="cdxIconTrash"></cdx-icon> Remove</cdx-button>
					</template>
					<div class="iw-details">
						<cdx-field class="iw-details__field iw-details__field--title" :status="conflictOf( f.id ) ? 'error' : 'default'" :messages="fieldMessages( f.id )">
							<template #label>Title</template>
							<template #description>The name of the file page. Change it if you like. We add “.{{ extOf( f ) }}” for you.</template>
							<div v-if="titlePending( f )" class="iw-details__titleloading">
								<cdx-progress-indicator show-label>Generating title…</cdx-progress-indicator>
							</div>
							<cdx-text-input v-else :model-value="titleValue( f )" @update:model-value="( v ) => onEdit( f.id, 'title', v )"></cdx-text-input>
						</cdx-field>

						<cdx-field class="iw-details__field iw-details__field--description">
							<template #label>Description</template>
							<cdx-text-area :model-value="val( f.id, 'description' )" :placeholder="isLogo( f ) ? 'Anything worth knowing, such as when it was used (optional).' : 'What\'s happening in the photo (optional).'" @update:model-value="( v ) => onEdit( f.id, 'description', v )"></cdx-text-area>
							<div v-if="isFirst( f )" class="iw-details__copyall">
								<cdx-button weight="quiet" action="progressive" @click="applyToAll( 'description' )">Copy description to all photos</cdx-button>
							</div>
						</cdx-field>

						<cdx-field class="iw-details__field iw-details__field--categories">
							<template #label>Categories</template>
							<template #description>{{ isLogo( f ) ?
								'We’ve added the logo categories. Remove any that don’t fit, and add any others you like.' :
								'We’ve added the park’s category. Remove it if this photo doesn’t belong there, and add any others you like.' }}</template>
							<category-picker
								:categories="categoriesOf( f )"
								@change="( c ) => onCategories( f.id, c )"
							></category-picker>
							<div v-if="isFirst( f )" class="iw-details__copyall">
								<cdx-button weight="quiet" action="progressive" @click="copyCategoriesToAll">Copy categories to all photos</cdx-button>
							</div>
						</cdx-field>

						<!-- A logo has no date taken or camera position to give, and
						     publishes none of what its file carries. -->
						<cdx-field v-if="!isLogo( f )" class="iw-details__field iw-details__field--date">
							<template #label>Date taken</template>
							<cdx-text-input :model-value="val( f.id, 'date' )" input-type="date" @update:model-value="( v ) => onEdit( f.id, 'date', v )"></cdx-text-input>
							<div v-if="isFirst( f )" class="iw-details__copyall">
								<cdx-button weight="quiet" action="progressive" @click="applyToAll( 'date' )">Copy date to all photos</cdx-button>
							</div>
						</cdx-field>

						<!-- A fieldset, so the three inputs don't all inherit the field's one
						     input id; each takes its own and its own visible label instead of a
						     placeholder, which vanished once EXIF filled the box. -->
						<cdx-field v-if="!isLogo( f )" class="iw-details__field iw-details__field--coords" is-fieldset>
							<template #label>Location &amp; heading</template>
							<!-- Clearing the boxes only drops |latitude= etc. from the page; the
							     EXIF stays in the file and on its page, so don't imply otherwise. -->
							<template v-if="f.exif && f.exif.gps" #description>We read these from the photo. They're published with it, and stay in the file even if you clear these boxes.</template>
							<div class="iw-coordrow">
								<div class="iw-coordrow__item">
									<label class="iw-coordrow__label" :for="rowDomId( f.id ) + '-lat'">Latitude</label>
									<cdx-text-input :id="rowDomId( f.id ) + '-lat'" :model-value="val( f.id, 'lat' )" @update:model-value="( v ) => onEdit( f.id, 'lat', v )"></cdx-text-input>
								</div>
								<div class="iw-coordrow__item">
									<label class="iw-coordrow__label" :for="rowDomId( f.id ) + '-lon'">Longitude</label>
									<cdx-text-input :id="rowDomId( f.id ) + '-lon'" :model-value="val( f.id, 'lon' )" @update:model-value="( v ) => onEdit( f.id, 'lon', v )"></cdx-text-input>
								</div>
								<div class="iw-coordrow__item">
									<label class="iw-coordrow__label" :for="rowDomId( f.id ) + '-heading'">Heading (°)</label>
									<cdx-text-input :id="rowDomId( f.id ) + '-heading'" :model-value="val( f.id, 'heading' )" @update:model-value="( v ) => onEdit( f.id, 'heading', v )"></cdx-text-input>
								</div>
							</div>
						</cdx-field>
					</div>
				</photo-row>
			</div>
		</template>

		<div class="iw-stage__actions">
			<cdx-message v-if="conflicts.length" type="error" inline class="iw-details__gatemsg">
				Fix the {{ conflicts.length }} highlighted title{{ conflicts.length > 1 ? 's' : '' }} to continue.
			</cdx-message>
			<cdx-button weight="primary" action="progressive" :disabled="checking" @click="publish">
				{{ checking ? 'Checking titles…' : 'Publish' }}
			</cdx-button>
		</div>
	</div>
</template>

<script>
// Per-photo details, shown as an always-on list (one photo-row per file):
// editable title (auto "Ride (Park) YYYY NN", overridable), description, a Codex
// date input, and Latitude / Longitude / Heading. Date, coordinates and heading
// pre-fill from the stashed EXIF; edits auto-commit per photo. Batch-aware
// titles keep same-subject siblings numbered 01, 02, … (what they'll publish as).
//
// Publish is a gate: it runs resolveBatch to lock in every photo's final title
// (auto titles numbered against the wiki + in-batch siblings; hand-typed ones
// checked for clashes) and only advances when nothing blocks. Any hand-typed
// title that hits an existing file or duplicates another photo is surfaced both
// as a jump-list at the top and an inline error on the row — the batch can be
// 100+ photos, so a clash has to be findable without scrolling the whole list.
const { defineComponent, reactive, ref, computed, watch, onMounted } = require( 'vue' );
const { CdxField, CdxTextArea, CdxTextInput, CdxButton, CdxIcon, CdxProgressIndicator, CdxMessage } = require( '@wikimedia/codex' );
const { cdxIconTrash } = require( './icons.json' );
const PhotoRow = require( './image-wizard-photo-row.vue' );
const Option   = require( './image-wizard-option.vue' );
const CategoryPicker = require( './image-wizard-category-picker.vue' );
const api = require( './image-wizard-api.js' );

function blankDraft() {
	return { title: '', description: '', date: '', lat: '', lon: '', heading: '' };
}
function trimOrNull( v ) {
	const s = String( v == null ? '' : v ).trim();
	return s || null;
}
// Mirrors api.extForPhoto — the hint under the Title field has to name the
// extension the photo will ACTUALLY publish under, and for a fetched photo that
// is the stashed one, not whatever its display title happens to end in.
function extOf( photo ) {
	if ( photo && photo.stashExt ) { return String( photo.stashExt ).toLowerCase(); }
	const m = String( ( photo && photo.name ) || '' ).match( /\.([a-z0-9]{2,5})(?:\?|#|$)/i );
	return m ? m[ 1 ].toLowerCase() : 'jpg';
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardDetailsStage',
	components: { PhotoRow, ImageWizardOption: Option, CategoryPicker, CdxField, CdxTextArea, CdxTextInput, CdxButton, CdxIcon, CdxProgressIndicator, CdxMessage },

	props: {
		files: { type: Array, default: function () { return []; } },
		// Set only on an in-place run: the page the photos were dropped on, whose
		// subject they were tagged with without ever being asked. Empty string
		// means "the user chose this subject themselves", so say nothing.
		subjectLabel: { type: String, default: '' },
		// A relocated ride's parks (current first, then former stints), when there
		// is more than one. null / one entry means no choice to offer.
		locations: { type: Array, default: null }
	},
	emits: [ 'apply', 'apply-subject', 'commit', 'continue', 'reveal-subject', 'set-location', 'remove' ],

	setup( props, { emit } ) {
		// One editable draft per photo, seeded from its details + stashed EXIF.
		const drafts      = reactive( {} );
		const batchTitles = ref( {} ); // id -> de-conflicted "stem NN"
		// True while previewBatchTitles is in flight and we've no auto-titles yet.
		// De-conflicting many photos can take a moment (it checks the wiki), during
		// which a blank title box would otherwise look editable — flag it as busy.
		const titlesLoading = ref( true );
		// Publish-gate state: conflicts surfaced by the last resolveBatch, and a
		// busy flag while that check (a wiki round-trip) is in flight.
		const conflicts = ref( [] );  // [ { id, reason } ]
		const checking  = ref( false );

		// ── Location (relocated rides only) ──────────────────────────────────
		// The batch is filed against whichever park the user picks here. main
		// stamps the default — current, or the stint a gallery trigger nominated —
		// before this stage exists, so nothing is pushed on mount.
		// Where a logo was "taken" means nothing, so a batch of them never asks.
		function isLogo( photo ) { return !!( photo && photo.subject && photo.subject.logo ); }
		const allLogos = computed( function () { return props.files.length > 0 && props.files.every( isLogo ); } );
		const showLocations  = computed( function () {
			return Array.isArray( props.locations ) && props.locations.length > 1 && !allLogos.value;
		} );

		// The selection is read back off the photos, not held here: this stage
		// remounts on Back, and a local copy would reset to the default while the
		// photos kept the reader's choice. `picked` only breaks a tie between two
		// stints that file identically (the ride left a park and came back).
		function locationMatches( loc, s ) {
			if ( !loc ) { return false; }
			const park = ( loc.park && loc.park.page ) || '';
			const ride = s.rides && s.rides[ 0 ] && s.rides[ 0 ].name;
			return park === ( ( s.park && s.park.page ) || '' ) &&
				( loc.operator || '' ) === ( s.operator || '' ) &&
				( !loc.rideName || !ride || loc.rideName === ride );
		}
		const picked = ref( null );
		const selectedLocation = computed( function () {
			const list = props.locations || [];
			const s = ( props.files[ 0 ] && props.files[ 0 ].subject ) || {};
			if ( picked.value !== null && locationMatches( list[ picked.value ], s ) ) {
				return picked.value;
			}
			return list.findIndex( function ( l ) { return locationMatches( l, s ); } );
		} );

		// A location is a park OR a showman — a travelling spell, present or past,
		// has no park to name, so the operator names it instead ("with John
		// Wheatley"). The era goes on the option's second line.
		function locationLabel( loc ) {
			if ( !loc ) { return ''; }
			const park = loc.park && ( loc.park.name || loc.park.page );
			const where = park || ( loc.operator ? 'with ' + loc.operator : '' );
			if ( loc.present ) {
				return where || 'No park (travelling)';
			}
			return where || loc.era || '';
		}
		function locationEra( loc ) {
			if ( !loc ) { return ''; }
			if ( loc.present ) { return 'Now'; }
			const where = ( loc.park && ( loc.park.name || loc.park.page ) ) || loc.operator;
			return where ? ( loc.era || '' ) : '';
		}
		function selectLocation( i ) {
			picked.value = i;
			emit( 'set-location', props.locations[ i ] );
		}

		function loadDrafts() {
			props.files.forEach( function ( photo ) {
				const d = photo.details || {};
				const exif = photo.exif || {};
				const gps = exif.gps || {};
				drafts[ photo.id ] = Object.assign( blankDraft(), {
					title:       d.title || '',
					description: d.description || '',
					date:        d.date || exif.date || '',
					lat:         d.lat != null ? d.lat : ( gps.lat != null ? String( gps.lat ) : '' ),
					lon:         d.lon != null ? d.lon : ( gps.lon != null ? String( gps.lon ) : '' ),
					heading:     d.heading != null ? d.heading : ( exif.heading != null ? String( exif.heading ) : '' )
				} );
			} );
		}
		loadDrafts();

		// Each recompute queries the wiki for taken NN, so a fast switch A→B→A can
		// leave two in flight; without this guard an earlier one resolving last
		// would stamp a stale number over the current location's. Only the newest
		// call's result is allowed to land.
		let recomputeSeq = 0;
		function recomputeBatch() {
			const seq = ++recomputeSeq;
			titlesLoading.value = true;
			api.previewBatchTitles( props.files )
				.then( function ( m ) { if ( seq === recomputeSeq ) { batchTitles.value = m; } } )
				.catch( function () {} )
				.then( function () { if ( seq === recomputeSeq ) { titlesLoading.value = false; } } );
		}
		onMounted( recomputeBatch );

		// The auto-title is "Ride (Park) year", so it has to follow a park change:
		// switching an in-place batch to a former location (or correcting the whole
		// subject through the escape hatch) re-points subject.park, and a stale
		// cached title would then publish the wrong park. Keyed on a signature of
		// every photo's park so it fires on that and nothing else — not on a
		// keystroke in the title box. A user-edited title is used verbatim
		// (previewBatchTitles skips it), so this never clobbers hand-typed names.
		watch(
			function () {
				return props.files.map( function ( f ) {
					const s = f.subject || {};
					const park = ( s.park && ( s.park.page || s.park.name ) ) || ( s.parkNone ? '∅' : '' );
					// The ride's display name moves with a former location too, and
					// the title is "Ride (Park) year" — so a stint that shares the
					// current park but renamed the ride still has to re-title.
					const ride = ( ( s.rides && s.rides[ 0 ] ) &&
						( s.rides[ 0 ].name || s.rides[ 0 ].page ) ) || '';
					// A logo titles as "X logo", so flipping it in place re-titles.
					const logo = s.logo ? 'L:' + ( ( s.company && s.company.page ) || '' ) : '';
					// "Something else" keeps the photo's own name, so the kind matters too.
					const kinds = ( Array.isArray( s.types ) ? s.types : [ s.type ] ).join( '+' );
					return park + '@' + ride + logo + '#' + kinds;
				} ).join( '|' );
			},
			recomputeBatch
		);

		// A removed photo frees its number in a run of same-subject titles, and
		// takes any conflict flagged against it along with it.
		watch(
			function () { return props.files.map( function ( f ) { return f.id; } ).join( '|' ); },
			function () {
				const ids = new Set( props.files.map( function ( f ) { return f.id; } ) );
				conflicts.value = conflicts.value.filter( function ( c ) { return ids.has( c.id ); } );
				recomputeBatch();
			}
		);

		function val( id, k ) { return ( drafts[ id ] || {} )[ k ] || ''; }
		function titleValue( photo ) { return val( photo.id, 'title' ) || batchTitles.value[ photo.id ] || ''; }
		// Show the busy indicator only while there's genuinely no title to show yet:
		// no user-typed title and no auto-title has arrived for this photo.
		function titlePending( photo ) {
			return titlesLoading.value && !val( photo.id, 'title' ) && !batchTitles.value[ photo.id ];
		}
		function isFirst( photo ) { return props.files.length > 1 && props.files[ 0 ] && props.files[ 0 ].id === photo.id; }

		function detailsOf( dr ) {
			return {
				title:       trimOrNull( dr.title ),
				description: trimOrNull( dr.description ),
				date:        trimOrNull( dr.date ),
				lat:         trimOrNull( dr.lat ),
				lon:         trimOrNull( dr.lon ),
				heading:     trimOrNull( dr.heading )
			};
		}
		function commit( id ) {
			const dr = drafts[ id ];
			if ( !dr ) { return; }
			emit( 'apply', [ { id: id, details: detailsOf( dr ) } ] );
		}
		// Push every draft onto its photo, whether or not anyone typed in it.
		//
		// Rows pre-fill date, coordinates and heading from the stashed EXIF, but
		// a draft only reaches photo.details through onEdit — so a row the user
		// simply read and accepted used to publish with its date and heading
		// dropped. Coordinates escaped that only because buildFilePageText falls
		// back to exif.gps independently.
		//
		// Committing at the gate means what the row SHOWS is what publishes, for
		// every field, by the same route.
		function commitAll() {
			const updates = props.files
				.filter( function ( photo ) { return drafts[ photo.id ]; } )
				.map( function ( photo ) {
					return { id: photo.id, details: detailsOf( drafts[ photo.id ] ) };
				} );
			if ( updates.length ) { emit( 'apply', updates ); }
		}
		function onEdit( id, field, value ) {
			drafts[ id ] = Object.assign( {}, drafts[ id ], { [ field ]: value } );
			commit( id );
			// Editing a flagged title clears its error immediately — the next
			// Publish re-checks from scratch anyway.
			if ( field === 'title' ) { clearConflict( id ); }
			if ( field === 'date' ) { recomputeBatch(); }
		}

		// ── Auto categories, made visible and removable ─────────────────────
		//
		// The auto category used to be computed at publish time inside
		// buildFilePageText and appended without ever being shown, which made it
		// un-removable — the one photo that genuinely doesn't belong in its park's
		// category had no way to say so.
		//
		// So it is materialised into the photo's category list HERE, where the
		// picker renders it as a chip like any other. This stage is the right home
		// because every path reaches it, including an in-place drop that skipped
		// Subject.
		//
		// `categoriesAuto` records what was last materialised, which is what makes
		// removal stick. Against the current auto set:
		//   • one that WAS auto and no longer is gets dropped, so correcting the
		//     park swaps its category rather than accumulating both;
		//   • one that is NEWLY auto gets added;
		//   • anything else is left alone — so deleting the park chip and then
		//     editing something unrelated does not bring it back.
		// Its presence also tells buildFilePageText the list is complete and it
		// must not compute auto categories itself.
		function bareName( name ) {
			return String( name == null ? '' : name ).replace( /^Category:/, '' );
		}
		function syncAutoCategories() {
			const updates = [];
			props.files.forEach( function ( photo ) {
				const s = photo.subject || {};
				const auto = api.autoCategories( s ).map( bareName );
				const prevAuto = s.categoriesAuto || [];
				const settled = s.categoriesAuto !== undefined &&
					JSON.stringify( auto ) === JSON.stringify( prevAuto );
				if ( settled ) { return; }
				const stale = prevAuto.filter( function ( c ) { return auto.indexOf( c ) === -1; } );
				const next = ( s.categories || [] ).filter( function ( c ) {
					return stale.indexOf( c ) === -1;
				} );
				auto.forEach( function ( c ) {
					if ( prevAuto.indexOf( c ) === -1 && next.indexOf( c ) === -1 ) { next.push( c ); }
				} );
				updates.push( { id: photo.id, subject: Object.assign( {}, s, {
					categories: next, categoriesAuto: auto
				} ) } );
			} );
			if ( updates.length ) { emit( 'apply-subject', updates ); }
		}
		onMounted( syncAutoCategories );
		// Re-sync when the auto answer itself changes — a location switch, or a
		// correction made through the Subject escape hatch. Keyed on the computed
		// categories rather than on the subject, so a change that doesn't move
		// them (a date edit, a description) doesn't churn the list.
		watch(
			function () {
				return props.files.map( function ( f ) {
					return api.autoCategories( f.subject || {} ).join( '|' );
				} ).join( '¦' );
			},
			syncAutoCategories
		);

		// ── Categories ──────────────────────────────────────────────────────
		// Categories are the one Details field that is not a `details` value: they
		// live on the subject, alongside the cascade's own "Other" picker, so that
		// a photo has ONE category list however it was reached. Hence a separate
		// event — `apply` merges into details and would file them in the wrong
		// place, where buildFilePageText would never find them.
		function categoriesOf( photo ) {
			return ( ( photo.subject || {} ).categories ) || [];
		}
		function subjectWithCategories( photo, categories ) {
			return Object.assign( {}, photo.subject || {}, { categories: categories || [] } );
		}
		function onCategories( id, categories ) {
			const photo = props.files.find( function ( f ) { return f.id === id; } );
			if ( !photo ) { return; }
			emit( 'apply-subject', [ { id: id, subject: subjectWithCategories( photo, categories ) } ] );
		}
		// The batch-level shortcut, matching the date/description ones. Kept
		// separate from applyToAll because that one copies a `details` field.
		function copyCategoriesToAll() {
			const first = props.files[ 0 ];
			if ( !first ) { return; }
			const categories = categoriesOf( first );
			const updates = props.files
				.filter( function ( photo ) { return photo.id !== first.id; } )
				.map( function ( photo ) {
					return { id: photo.id, subject: subjectWithCategories( photo, categories.slice() ) };
				} );
			if ( updates.length ) { emit( 'apply-subject', updates ); }
		}

		// Copy one field from the first photo onto every other photo — a shortcut
		// for shared date / description across a batch shot at one place and time.
		function applyToAll( field ) {
			const first = props.files[ 0 ];
			if ( !first ) { return; }
			const value = val( first.id, field );
			const updates = [];
			props.files.forEach( function ( photo ) {
				if ( photo.id === first.id ) { return; }
				const dr = Object.assign( {}, drafts[ photo.id ], { [ field ]: value } );
				drafts[ photo.id ] = dr;
				updates.push( { id: photo.id, details: detailsOf( dr ) } );
			} );
			if ( updates.length ) { emit( 'apply', updates ); }
			if ( field === 'date' ) { recomputeBatch(); }
		}

		// ── Publish gate ────────────────────────────────────────────────────
		function conflictOf( id ) {
			return conflicts.value.find( function ( c ) { return c.id === id; } ) || null;
		}
		function clearConflict( id ) {
			if ( conflictOf( id ) ) {
				conflicts.value = conflicts.value.filter( function ( c ) { return c.id !== id; } );
			}
		}
		function indexOf( id ) {
			const i = props.files.findIndex( function ( f ) { return f.id === id; } );
			return i < 0 ? '?' : i + 1;
		}
		function titleOf( id ) { return titleValue( { id: id } ); }
		function reasonText( reason ) {
			return reason === 'exists' ?
				'already exists on the wiki' :
				'duplicated by another photo in this batch';
		}
		function fieldMessages( id ) {
			const c = conflictOf( id );
			if ( !c ) { return {}; }
			return { error: c.reason === 'exists' ?
				'A file with this name already exists. Pick a different title.' :
				'Another photo in this batch has this title. Give one of them a different title.' };
		}

		function rowDomId( id ) { return 'iw-detail-row-' + id; }
		function jumpTo( id ) {
			const el = document.getElementById( rowDomId( id ) );
			if ( el && el.scrollIntoView ) {
				// An explicit 'smooth' beats CSS scroll-behavior, so Citizen's
				// reduced-motion and performance-mode rules never reach it.
				const still = window.matchMedia( '( prefers-reduced-motion: reduce )' ).matches ||
					document.documentElement.classList.contains( 'citizen-feature-performance-mode-clientpref-1' );
				el.scrollIntoView( { behavior: still ? 'auto' : 'smooth', block: 'center' } );
				el.classList.add( 'iw-photorow--flash' );
				setTimeout( function () { el.classList.remove( 'iw-photorow--flash' ); }, 1200 );
			}
		}

		// Publish: resolve+lock every title, block on any unfixable clash, else
		// commit the allocation onto the photos and advance to Finish.
		function publish() {
			if ( checking.value ) { return; }
			// Before anything that can bail out: both the conflict path and the
			// failure path below leave the stage, so the drafts have to be on the
			// photos by now regardless of which way this goes.
			commitAll();
			checking.value = true;
			api.resolveBatch( props.files )
				.then( function ( res ) {
					conflicts.value = res.conflicts || [];
					if ( conflicts.value.length ) {
						checking.value = false;
						jumpTo( conflicts.value[ 0 ].id );
						return;
					}
					emit( 'commit', res.allocations || {} );
					emit( 'continue' );
				} )
				.catch( function () {
					// A failed check shouldn't strand the user — the publish path
					// re-allocates and guards collisions on its own. Proceed.
					checking.value = false;
					emit( 'continue' );
				} );
		}

		return {
			cdxIconTrash,
			extOf, val, titleValue, titlePending, isFirst, onEdit, applyToAll, isLogo, allLogos,
			categoriesOf, onCategories, copyCategoriesToAll, syncAutoCategories,
			conflicts, checking, conflictOf, indexOf, titleOf, reasonText,
			fieldMessages, rowDomId, jumpTo, publish,
			showLocations, selectedLocation, locationLabel, locationEra, selectLocation
		};
	}
} );
</script>
