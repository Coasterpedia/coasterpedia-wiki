<template>
	<div class="iw-stage iw-stage--subject">
		<p v-if="!files.length" class="iw-stage__todo">No photos to tag.</p>

		<template v-else>
			<div v-if="heading || sub" class="iw-stage__head">
				<h2 v-if="heading" class="iw-stage__title">{{ heading }}</h2>
				<p v-if="sub" class="iw-stage__sub">{{ sub }}</p>
			</div>

			<!-- Set a park for every photo that still needs one -->
			<div v-if="files.length > 1 && parkless.length" class="iw-setpark">
				<p class="iw-setpark__label">All from the same park? Set it for the {{ parkless.length }} photo(s) without one:</p>
				<park-picker :gps="parklessGps" :park="null" :park-unknown="false" :park-none="false" :allow-none="false" :country="null" @change="onSetParkAll"></park-picker>
			</div>

			<!-- Grab every unfinished photo in one tap to tag them together, or
			     drop the selected ones from the upload. Never the whole batch:
			     closing the wizard does that. -->
			<div v-if="files.length > 1 && ( incomplete.length || canRemove )" class="iw-subject__toolbar">
				<button v-if="incomplete.length" type="button" class="iw-linkbtn" @click="selectUntagged">Select all untagged ({{ untaggedPick.length }})</button>
				<cdx-button v-if="canRemove" weight="quiet" action="destructive" @click="removeSelected">
					<cdx-icon :icon="cdxIconTrash"></cdx-icon>
					{{ selectedIds.length === 1 ? 'Remove the selected photo' : 'Remove the ' + selectedIds.length + ' selected photos' }}
				</cdx-button>
			</div>

			<!-- Gallery. Hidden by the file-page editor, where there is exactly one
			     photo, it is already on the page behind the dialog, and the only
			     thing tapping its card could do is DESELECT it and hide the
			     cascade — the opposite of what a single-photo editor wants. -->
			<div v-if="gallery" class="iw-gallery">
				<button
					v-for="f in files"
					:key="f.id"
					type="button"
					class="iw-gcard"
					:class="{ 'iw-gcard--selected': isSelected( f.id ), 'iw-gcard--untagged': !isComplete( f ) }"
					@click="toggleSelect( f.id )"
				>
					<img v-if="f.thumb" :src="f.thumb" class="iw-gcard__img" alt="">
					<span class="iw-gcard__tag">{{ tagLabel( f ) || 'Untagged' }}</span>
				</button>
			</div>

			<!-- Tagging the current selection. No box round it: the cascade
			     follows the gallery it depends on, and the heading already says
			     which photos it acts on (DR-002 §2.2). -->
			<div v-if="selectedIds.length" class="iw-tagging">
				<p v-if="selectedIds.length > 1" class="iw-tagging__heading">Tagging {{ selectedIds.length }} photos together</p>
				<cascade :draft="draft" :gps="selectionGps" :selection-key="selectionKey" @update="onCascadeUpdate"></cascade>
			</div>
			<p v-else class="iw-stage__sub">Tap a photo above to start tagging.</p>
		</template>

		<div v-if="cta" class="iw-stage__actions">
			<span v-if="files.length && !allComplete" class="iw-stage__warn">{{ incompleteText }}</span>
			<cdx-button weight="primary" action="progressive" :disabled="!allComplete" @click="$emit( 'continue' )">{{ cta }}</cdx-button>
		</div>
	</div>
</template>

<script>
// Subject stage. A gallery where tapping a photo selects it (multiple at once);
// the cascade below tags the whole selection live — edits apply immediately, so
// there's no Save step. Each photo shows its tag, incomplete ones are flagged, and
// Continue is blocked until every photo's journey is fully resolved (see
// isComplete: type, then park, then ride where the cascade asks for them). "Set a park for all
// untagged" gap-fills park (GPS-suggested). A photo can carry several rides, and
// several KINDS — a frame holding a coaster and the flat ride beside it tags as
// both — so the stored subject keys off `types` (a list) rather than `type`.
const { defineComponent, ref, reactive, computed, watch } = require( 'vue' );
const { CdxButton, CdxIcon } = require( '@wikimedia/codex' );
const { cdxIconTrash } = require( './icons.json' );
const Cascade    = require( './image-wizard-cascade.vue' );
const ParkPicker = require( './image-wizard-park-picker.vue' );

const TYPE_LABEL = { coaster: 'Coaster', ride: 'Ride', 'water slide': 'Water slide', park: 'Park', other: 'Other', notsure: 'Not sure', company: 'Company' };
const NOUN = { coaster: 'Coaster', ride: 'Ride', 'water slide': 'Water Slide' };
// Which types carry a park / a specific ride (mirrors the cascade's rules).
const PARK_TYPES = { coaster: true, ride: true, 'water slide': true, park: true };
const RIDE_TYPES = { coaster: true, ride: true, 'water slide': true };

// A photo's kinds. A list since one frame can hold a coaster and the flat ride
// beside it; `type` is the older single-kind shape and still what the in-place
// payload (Module:ImageGallery) supplies, so both are read. Mirrors typesOf in
// the api and the cascade's own `types`.
function typesOf( s ) {
	if ( !s ) { return []; }
	if ( Array.isArray( s.types ) ) { return s.types.filter( Boolean ); }
	return s.type ? [ s.type ] : [];
}
function anyType( s, map ) { return typesOf( s ).some( ( t ) => !!map[ t ] ); }

function blankDraft() {
	return {
		types: [], type: null, extraTypes: [], categoriesAuto: undefined, park: null, parkUnknown: false, parkNone: false, country: null,
		rides: [], rideUnknown: false, operator: null, categories: [], logo: false, company: null
	};
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardSubjectStage',
	components: { CdxButton, CdxIcon, Cascade, ParkPicker },

	props: {
		files: { type: Array, default: function () { return []; } },
		// The framing, so this stage can also BE a panel rather than a step. The
		// file-page editor reuses it with one synthetic photo and supplies its own
		// heading and no CTA (its dialog owns the Save button, which has to gate on
		// more than the subject). Defaults are the wizard's own wording, so the
		// step itself is unchanged.
		heading: { type: String, default: 'Tag your photos' },
		sub: { type: String, default: 'Tap photos of the same subject, then tag them together. Each photo needs at least a type.' },
		// '' hides the action row entirely.
		cta: { type: String, default: 'Continue' },
		gallery: { type: Boolean, default: true }
	},
	emits: [ 'apply', 'continue', 'complete', 'remove' ],

	setup( props, { emit } ) {
		const selectedIds = ref( props.files.length === 1 ? [ props.files[ 0 ].id ] : [] );
		const draft = reactive( blankDraft() );

		// A photo is "complete" only once its journey through the cascade is fully
		// resolved — not merely once it has a top-level type. This mirrors the steps
		// the cascade actually shows:
		//   • other / notsure       → type alone is enough (no park, no ride).
		//   • park                   → type + a resolved park (a park chosen,
		//                              "I'm not sure where" → parkUnknown, or
		//                              "no park" → parkNone).
		//   • coaster/ride/waterslide→ type + a resolved park, then a resolved ride.
		//     The ride step appears once the park question is ANSWERED — either a
		//     concrete park (with a page) or "no park", which searches attractions
		//     wiki-wide. Only "not sure where" leaves no ride to pick, so park-level
		//     is as complete as it gets there. Otherwise a ride must be chosen or
		//     marked "I'm not sure" (rideUnknown).
		//   • a company's logo      → type + the company.
		function isComplete( f ) {
			const s = f.subject;
			if ( !typesOf( s ).length ) { return false; }
			if ( s.logo && typesOf( s )[ 0 ] === 'company' ) { return !!( s.company && s.company.page ); }
			if ( !anyType( s, PARK_TYPES ) ) { return true; }
			// parkNone only resolves the question for types that HAVE a ride to fall
			// back on; a photo of "the park itself" with no park is not a subject.
			const isRide = anyType( s, RIDE_TYPES );
			const parkResolved = !!( ( s.park && s.park.page ) || s.parkUnknown ||
				( s.parkNone && isRide ) );
			if ( !parkResolved ) { return false; }
			if ( !isRide || s.parkUnknown ) { return true; }
			// One ride is enough however many kinds are ticked: the kinds say what is
			// in the frame, and a contributor who names the coaster but can't name the
			// flat ride beside it has still done more than "not sure". Holding out for
			// one per kind would block the exact photo this supports.
			return !!( ( s.rides && s.rides.length ) || s.rideUnknown );
		}
		const incomplete = computed( () => props.files.filter( ( f ) => !isComplete( f ) ) );
		// "1 photo(s) still need finishing." told the reader neither how many nor
		// what was missing. This agrees with its own number and names the thing.
		const incompleteText = computed( () => {
			const n = incomplete.value.length;
			return n === 1 ?
				'1 file still needs a subject.' :
				n + ' files still need a subject.';
		} );
		const allComplete = computed( () => props.files.length > 0 && props.files.every( isComplete ) );
		// For a host that owns its own action button (the file-page editor's Save)
		// and must gate on exactly the rule above rather than a second copy of it.
		watch( allComplete, ( v ) => emit( 'complete', v ), { immediate: true } );

		// "Set a park for all" targets photos that could have a park but don't yet
		// — NOT photos missing a type. (Filling a park doesn't give a photo a type,
		// so keying the panel on "untagged" left it stuck showing photos that were
		// already parked and made setting a park look like it did nothing.) Photos
		// tagged Other / Not sure, or already marked park-unknown, are excluded.
		function hasPark( f ) {
			const p = f.subject && f.subject.park;
			return !!( p && ( p.page || p.name ) );
		}
		function needsPark( f ) {
			const s = f.subject || {};
			// A logo is not a photo taken at a park, and a park's own logo is
			// answered by the cascade.
			if ( s.logo ) { return false; }
			// parkNone is an answer, not a gap — bulk gap-filling must not overwrite
			// a deliberate "this ride has no park".
			if ( hasPark( f ) || s.parkUnknown || s.parkNone ) { return false; }
			if ( typesOf( s ).length && !anyType( s, PARK_TYPES ) ) { return false; }
			return true;
		}
		const parkless = computed( () => props.files.filter( needsPark ) );

		function gpsOf( ids ) {
			for ( let i = 0; i < ids.length; i++ ) {
				const f = props.files.find( ( x ) => x.id === ids[ i ] );
				if ( f && f.exif && f.exif.gps ) { return f.exif.gps; }
			}
			return null;
		}
		const selectionGps = computed( () => gpsOf( selectedIds.value ) );
		// What the cascade resets its collapse state on: a new photo or group is
		// a new set of answers, so its answered blocks re-collapse.
		const selectionKey = computed( () => selectedIds.value.join( ',' ) );
		const parklessGps  = computed( () => gpsOf( parkless.value.map( ( f ) => f.id ) ) );

		function tagLabel( f ) {
			const s = f.subject;
			if ( !s ) { return null; }
			if ( s.logo ) {
				const what = photoLabel( s );
				return what ? what + ' logo' : 'Untagged logo';
			}
			return photoLabel( s );
		}
		function photoLabel( s ) {
			if ( s.logo && s.company ) { return s.company.name || s.company.page; }
			const kinds = typesOf( s );
			if ( s.rides && s.rides.length ) { return s.rides.map( ( r ) => r.name || r.page ).join( ', ' ); }
			// "Unidentified Coaster" needs one noun to be a label. Several kinds with
			// nothing named falls through to the park, which is what is actually known
			// about the photo (matching how the api titles it).
			if ( s.rideUnknown && kinds.length === 1 && NOUN[ kinds[ 0 ] ] ) {
				return 'Unidentified ' + NOUN[ kinds[ 0 ] ];
			}
			if ( s.park ) { return s.park.page || s.park.name; }
			if ( kinds.indexOf( 'other' ) !== -1 && s.categories && s.categories.length ) { return s.categories.join( ', ' ); }
			if ( kinds.length ) { return kinds.map( ( t ) => TYPE_LABEL[ t ] ).filter( Boolean ).join( ' + ' ); }
			return null;
		}

		// A stable, comparable signature of a photo's tag — so we can tell whether
		// two photos are tagged the same (both blank counts as the same).
		function subjectKey( f ) {
			const s = ( f && f.subject ) || {};
			return JSON.stringify( {
				// Sorted: two photos tagged Coaster+Ride and Ride+Coaster are the same
				// tag, and grouping them is the whole point of the key.
				types: typesOf( s ).slice().sort(),
				park: ( s.park && ( s.park.page || s.park.name ) ) || null,
				parkUnknown: !!s.parkUnknown,
				parkNone: !!s.parkNone,
				country: s.country || null,
				rides: ( s.rides || [] ).map( ( r ) => r.page || r.name ).sort(),
				rideUnknown: !!s.rideUnknown,
				operator: s.operator || null,
				categories: ( s.categories || [] ).slice().sort(),
				// A logo and a photo are never tagged together, even untagged: the
				// cascade asks them different questions.
				logo: !!s.logo,
				company: ( s.company && s.company.page ) || null
			} );
		}
		function fileById( id ) { return props.files.find( ( x ) => x.id === id ); }

		// Bulk-select every unfinished photo so they can be tagged in one pass.
		// Bypasses toggleSelect's same-tag grouping guard on purpose: this is an
		// explicit "tag these together" action, and any subsequent cascade edit
		// applies to the whole group (as the panel's heading makes clear).
		// Logos and photos are asked different questions, so a mixed batch selects
		// the untagged of whichever kind comes first.
		const untaggedPick = computed( () => {
			const first = incomplete.value[ 0 ];
			const logo = !!( first && first.subject && first.subject.logo );
			return incomplete.value.filter( ( f ) => !!( f.subject && f.subject.logo ) === logo );
		} );
		function selectUntagged() { selectedIds.value = untaggedPick.value.map( ( f ) => f.id ); }

		const canRemove = computed( () => props.gallery &&
			selectedIds.value.length > 0 && selectedIds.value.length < props.files.length );
		function removeSelected() {
			if ( !canRemove.value ) { return; }
			const ids = selectedIds.value.slice();
			selectedIds.value = [];
			emit( 'remove', ids );
		}

		function isSelected( id ) { return selectedIds.value.indexOf( id ) !== -1; }
		function toggleSelect( id ) {
			if ( isSelected( id ) ) {
				selectedIds.value = selectedIds.value.filter( ( x ) => x !== id );
				return;
			}
			// Only GROUP photos that share the same tag. Tapping a photo whose tags
			// differ from the current selection SWITCHES to it (selects it alone)
			// rather than absorbing it into a group — grouping mixed photos made the
			// panel show the anchor's tag as if the newcomer had it, and a later edit
			// would clobber the newcomer's distinct tag.
			const key = subjectKey( fileById( id ) );
			const groupable = selectedIds.value.length > 0 &&
				selectedIds.value.every( ( sid ) => subjectKey( fileById( sid ) ) === key );
			selectedIds.value = groupable ? selectedIds.value.concat( id ) : [ id ];
		}

		function loadDraft() {
			const first = props.files.find( ( f ) => f.id === selectedIds.value[ 0 ] );
			const s = ( first && first.subject ) || {};
			const kinds = typesOf( s );
			Object.assign( draft, blankDraft(), {
				types: kinds, type: kinds.length === 1 ? kinds[ 0 ] : null,
				extraTypes: s.extraTypes ? s.extraTypes.slice() : [],
				categoriesAuto: s.categoriesAuto ? s.categoriesAuto.slice() : undefined,
				park: s.park || null, parkUnknown: !!s.parkUnknown,
				parkNone: !!s.parkNone,
				country: s.country || null, rides: s.rides ? s.rides.slice() : [], rideUnknown: !!s.rideUnknown,
				operator: s.operator || null,
				categories: s.categories ? s.categories.slice() : [],
				logo: !!s.logo,
				company: s.company || null
			} );
		}
		watch( selectedIds, loadDraft, { deep: true } );
		loadDraft();

		// Categories are the one part of the subject a HOST can change while this
		// stage is mounted, via the file-page editor's own field and its
		// "Suggested" chips. The draft is otherwise seeded once, so it kept the
		// page's original list and the next cascade edit wrote that back over the
		// additions.
		//
		// Only categories are re-seeded, deliberately: a full reload would undo the
		// cascade's non-destructive park/ride retention, since the draft keeps a
		// park across a Coaster → Other → Coaster round-trip while the stored
		// subject has it projected away.
		watch(
			function () {
				const first = props.files.find( ( f ) => f.id === selectedIds.value[ 0 ] );
				return ( ( first && first.subject && first.subject.categories ) || [] ).join( '|' );
			},
			function ( incoming ) {
				if ( incoming !== ( draft.categories || [] ).join( '|' ) ) {
					const first = props.files.find( ( f ) => f.id === selectedIds.value[ 0 ] );
					draft.categories = ( ( first && first.subject && first.subject.categories ) || [] ).slice();
				}
			}
		);

		function applyToSelected() {
			// The draft retains park/ride across type toggles; project it down to the
			// fields the chosen type actually uses so the stored subject stays clean.
			const kinds  = typesOf( draft );
			const isPark = kinds.some( ( t ) => !!PARK_TYPES[ t ] );
			const isRide = kinds.some( ( t ) => !!RIDE_TYPES[ t ] );
			const subj = {
				types: kinds,
				// The single-kind shape, kept alongside so anything still reading
				// `subject.type` (and the Cargo `type=` of a plain one-kind photo) is
				// unchanged. Null when several kinds are ticked — there is no one
				// answer, and a first-of-list would be a quiet lie. Readers that must
				// cope with a mix go through typesOf.
				type: kinds.length === 1 ? kinds[ 0 ] : null,
				park: isPark ? draft.park : null,
				parkUnknown: isPark ? draft.parkUnknown : false,
				// "No park" only means anything for a type that has a ride to stand on
				// its own (mirrors the cascade's allow-none gate).
				parkNone: isRide ? !!draft.parkNone : false,
				country: isPark ? draft.country : null,
				rides: isRide ? draft.rides : [],
				rideUnknown: isRide ? draft.rideUnknown : false,
				// The showman of a travelling-era pick — only meaningful for a
				// park-less ride (a real park adopted from a loan stint clears it).
				operator: ( isRide && draft.parkNone ) ? ( draft.operator || null ) : null,
				// Manual categories survive every type. They used to be projected
				// away for anything but "Other" — the one type with no auto bucket
				// — but the Details stage now offers them on any photo, and the
				// file-page editor seeds them with every category the page already
				// has. Discarding those here would silently strip a file's
				// categories the moment its subject was corrected.
				categories: draft.categories || [],
				// Type labels the cascade has no button for, carried through
				// untouched from whatever the page already said (see
				// api.subjectFromParams).
				extraTypes: draft.extraTypes || [],
				// What the Details stage last materialised as auto categories.
				// Carried rather than reset so that going Back, correcting the
				// park and returning SWAPS the park category — dropping it here
				// would leave Details unable to tell the stale one from a
				// deliberate manual pick, and both parks' categories would stick.
				categoriesAuto: draft.categoriesAuto,
				// Set by the Source step, never here: carried so a re-tag keeps it.
				logo: !!draft.logo,
				company: ( draft.logo && kinds.indexOf( 'company' ) !== -1 ) ? ( draft.company || null ) : null
			};
			const patches = selectedIds.value.map( ( id ) => ( { id: id, subject: Object.assign( {}, subj ) } ) );
			if ( patches.length ) { emit( 'apply', patches ); }
		}
		function onCascadeUpdate( nd ) { Object.assign( draft, nd ); applyToSelected(); }

		function onSetParkAll( patch ) {
			if ( !patch.park ) { return; }
			const patches = parkless.value.map( ( f ) => ( {
				id: f.id, subject: Object.assign( {}, f.subject || {}, { park: patch.park, parkUnknown: false, parkNone: false } )
			} ) );
			if ( patches.length ) { emit( 'apply', patches ); }
		}

		return {
			cdxIconTrash,
			selectedIds, draft, incomplete, incompleteText, allComplete, parkless, selectionGps, parklessGps, selectionKey,
			isComplete, isSelected, toggleSelect, selectUntagged, untaggedPick, canRemove, removeSelected, tagLabel, onCascadeUpdate, onSetParkAll
		};
	}
} );
</script>
