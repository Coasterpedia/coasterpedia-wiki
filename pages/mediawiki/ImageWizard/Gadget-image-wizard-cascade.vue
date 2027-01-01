<template>
	<div class="iw-cascade">
		<div class="iw-cascade__block">
			<!-- Answered blocks collapse to one line so the open question is always
			     the last thing on screen (DR-002 §2.1). Unlike the source picker
			     this does not close on choosing: the kinds multi-select, and
			     collapsing on the first tick would put the second one behind a
			     Change. A block reopens only on an explicit Change, and re-closes
			     when the selection moves to another photo. -->
			<!-- A logo belongs to one thing, so its kinds are one exclusive list:
			     nothing here combines, and there is no "or" rule to draw. -->
			<template v-if="open.type && isLogo">
				<p class="iw-cascade__label">Whose logo is it?</p>
				<div class="iw-optionlist">
					<image-wizard-option
						v-for="t in LOGO_TYPES"
						:key="t.value"
						:label="t.label"
						:selected="isType( t.value )"
						@select="onType( t.value )"
					></image-wizard-option>
				</div>
			</template>
			<template v-else-if="open.type">
				<p class="iw-cascade__label">What is this a photo of?</p>
				<p class="iw-cascade__hint">Pick more than one if the photo shows a mix.</p>
				<!-- One bordered list, not two grids of cards. The two halves still
				     behave differently -- above the rule the kinds combine, below it
				     each answer is about the whole photo and replaces everything --
				     but the rule is a row IN the list rather than a gap between two
				     boxes, so it reads as a break in one set of six instead of a
				     separator between two sets of three. -->
				<div class="iw-optionlist">
					<image-wizard-option
						v-for="t in ATTRACTION_TYPES"
						:key="t.value"
						:label="t.label"
						:selected="isType( t.value )"
						@select="onType( t.value )"
					></image-wizard-option>
					<p class="iw-cascade__or">or</p>
					<image-wizard-option
						v-for="t in WHOLE_PHOTO_TYPES"
						:key="t.value"
						:label="t.label"
						:selected="isType( t.value )"
						@select="onType( t.value )"
					></image-wizard-option>
				</div>
			</template>
			<p v-else class="iw-answer">
				<span class="iw-answer__label">{{ isLogo ? 'Logo of' : 'Photo of' }}</span>
				<span class="iw-answer__value">{{ typeAnswer }}</span>
				<button type="button" class="iw-linkbtn" @click="open.type = true">Change</button>
			</p>
		</div>

		<div v-if="showPark" class="iw-cascade__block">
			<template v-if="open.park">
				<p class="iw-cascade__label">{{ isType( 'park' ) ? 'Which park?' : 'Which park is it at?' }}</p>
				<park-picker
					:gps="gps"
					:park="draft.park"
					:park-unknown="draft.parkUnknown"
					:park-none="draft.parkNone"
					:allow-none="!isType( 'park' )"
					:country="draft.country"
					@change="onParkChange"
				></park-picker>
			</template>
			<p v-else class="iw-answer">
				<span class="iw-answer__label">Park</span>
				<span class="iw-answer__value">{{ parkAnswer }}</span>
				<button type="button" class="iw-linkbtn" @click="open.park = true">Change</button>
			</p>
		</div>

		<div v-if="showRide" class="iw-cascade__block">
			<template v-if="open.ride">
				<p class="iw-cascade__label">Which ride?</p>
				<p v-if="!isLogo" class="iw-cascade__hint">Pick more than one if the photo shows several.</p>
				<ride-picker
					:park-page="resolvedParkPage"
					:park-none="!!draft.parkNone"
					:types="rideTypes"
					:gps="gps"
					:rides="draft.rides || []"
					:ride-unknown="draft.rideUnknown"
					@change="onRideChange"
				></ride-picker>
			</template>
			<p v-else class="iw-answer">
				<span class="iw-answer__label">Ride</span>
				<span class="iw-answer__value">{{ rideAnswer }}</span>
				<button type="button" class="iw-linkbtn" @click="open.ride = true">Change</button>
			</p>
		</div>

		<div v-if="showCompany" class="iw-cascade__block">
			<template v-if="open.company">
				<p class="iw-cascade__label">Which company?</p>
				<company-picker
					:company="draft.company || null"
					@change="onCompanyChange"
				></company-picker>
			</template>
			<p v-else class="iw-answer">
				<span class="iw-answer__label">Company</span>
				<span class="iw-answer__value">{{ companyAnswer }}</span>
				<button type="button" class="iw-linkbtn" @click="open.company = true">Change</button>
			</p>
		</div>

		<div v-if="showCategories" class="iw-cascade__block">
			<template v-if="open.cat">
				<p class="iw-cascade__label">Categories</p>
				<p class="iw-cascade__hint">Optional. Search for one, or type a new one.</p>
				<category-picker
					:categories="draft.categories || []"
					@change="onCategoriesChange"
				></category-picker>
			</template>
			<p v-else class="iw-answer">
				<span class="iw-answer__label">Categories</span>
				<span class="iw-answer__value">{{ catAnswer }}</span>
				<button type="button" class="iw-linkbtn" @click="open.cat = true">Change</button>
			</p>
		</div>
	</div>
</template>

<script>
// The Type → Park → Ride cascade, controlled: reads a `draft` slice and emits
// `update` with the merged draft on every change, owning intra-cascade rules
// (Type = park/other/not-sure has no ride; a new park invalidates the ride).
// The parent decides what to do with the update (auto-commit or stage-to-Save).
//
// The type answer is a LIST (draft.types), because one frame really can hold a
// coaster and the flat ride beside it — Drayton Manor 2013 01 is the case that
// prompted this. The three attraction kinds multi-select among themselves; the
// three whole-photo answers (the park itself / other / not sure) are claims
// about the entire image and so stay mutually exclusive with everything.
const { defineComponent, computed, reactive, watch } = require( 'vue' );
const Option         = require( './image-wizard-option.vue' );
const ParkPicker     = require( './image-wizard-park-picker.vue' );
const RidePicker     = require( './image-wizard-ride-picker.vue' );
const CategoryPicker = require( './image-wizard-category-picker.vue' );
const CompanyPicker  = require( './image-wizard-company-picker.vue' );

// The kinds of attraction that can appear TOGETHER in one frame.
const ATTRACTION_TYPES = [
	{ value: 'coaster',     label: 'Coaster' },
	{ value: 'ride',        label: 'Flat ride / other ride' },
	{ value: 'water slide', label: 'Water slide' }
];
// Answers about the photo as a whole. Each excludes the others and every
// attraction kind — a shot IS an establishing view of the park, or it is a
// picture of some attractions in it, not both.
const WHOLE_PHOTO_TYPES = [
	{ value: 'park',        label: 'The park itself' },
	{ value: 'other',       label: 'Something else' },
	{ value: 'notsure',     label: 'Not sure' }
];
// Whose logo it is, when the Source step said the file is one. The ride kinds
// and `park` reuse the photo values, so the park and ride steps below work
// unchanged; `company` is the one kind only a logo has.
const LOGO_TYPES = [
	{ value: 'coaster',     label: 'A coaster' },
	{ value: 'ride',        label: 'A flat ride or other ride' },
	{ value: 'water slide', label: 'A water slide' },
	{ value: 'park',        label: 'A park' },
	{ value: 'company',     label: 'A company' },
	{ value: 'other',       label: 'Something else' }
];
// One lookup for every table, so a collapsed block cannot state a different
// label from the button that set it.
function labelOfType( value, logo ) {
	const list = logo ? LOGO_TYPES : ATTRACTION_TYPES.concat( WHOLE_PHOTO_TYPES );
	const hit = list.filter( function ( t ) { return t.value === value; } )[ 0 ];
	return hit ? hit.label : value;
}

// Types that sit at a park (so the Park step is shown).
const PARK_TYPES = { coaster: true, ride: true, 'water slide': true, park: true };
// Types that have a specific ride/attraction (so the Ride step is shown).
const RIDE_TYPES = { coaster: true, ride: true, 'water slide': true };

module.exports = exports = defineComponent( {
	name: 'ImageWizardCascade',
	components: { ImageWizardOption: Option, ParkPicker, RidePicker, CategoryPicker, CompanyPicker },

	props: {
		draft: { type: Object, required: true },
		gps:   { type: Object, default: null },
		// Changes when the host moves to a different photo or group. Collapse
		// state resets on it rather than on `draft`, which is re-seeded in place
		// (same object) and would give the cascade nothing to watch. A prop
		// rather than a :key so the pickers are not remounted and their rosters
		// not re-fetched on every selection change.
		selectionKey: { type: String, default: '' }
	},

	emits: [ 'update' ],

	setup( props, { emit } ) {
		// Tolerates the older single `type`: Module:ImageGallery's in-place payload
		// still names one kind, which is right there — the infobox IS the kind.
		const types = computed( () => {
			const d = props.draft;
			if ( Array.isArray( d.types ) ) { return d.types.filter( Boolean ); }
			return d.type ? [ d.type ] : [];
		} );
		function isType( value ) { return types.value.indexOf( value ) !== -1; }
		const isLogo = computed( () => !!props.draft.logo );
		// What the ride step searches. Only the attraction kinds — an exclusive
		// answer never coexists with one, so this is empty whenever the step is
		// hidden anyway.
		const rideTypes = computed( () => types.value.filter( ( t ) => !!RIDE_TYPES[ t ] ) );

		const showPark = computed( () => types.value.some( ( t ) => !!PARK_TYPES[ t ] ) );
		// The ride step needs the park question ANSWERED, not necessarily a park:
		// "no park" (a showman's / travelling ride, or a standalone attraction) is
		// a resolved answer and opens the step in wiki-wide search mode. Only an
		// unanswered or "not sure" park leaves it closed.
		const showRide = computed( () => rideTypes.value.length > 0 &&
			!!( ( props.draft.park && props.draft.park.page ) || props.draft.parkNone ) );
		// "Other" has no park/ride to key an auto-category off — offer a manual
		// category picker instead (the only type that gets one).
		const showCategories = computed( () => isType( 'other' ) );
		const showCompany = computed( () => isLogo.value && isType( 'company' ) );
		const resolvedParkPage = computed( () => ( props.draft.park && props.draft.park.page ) || null );

		function emitDraft( over ) {
			emit( 'update', Object.assign( {}, props.draft, over ) );
		}
		// Toggle a kind. Attraction kinds accumulate; the whole-photo answers
		// replace the lot (and are cleared by any attraction kind), because "this
		// is a photo of the park itself" and "there's a coaster in this" are
		// competing descriptions of the same frame, not additive ones.
		//
		// Deselecting the last kind is allowed and leaves the answer EMPTY — the
		// unanswered state, which the Subject stage already treats as incomplete.
		// Forcing a floor here would mean a mis-tap could not be undone without
		// picking something else first.
		//
		// Non-destructive on park/ride: they stay in the draft even when the kinds
		// no longer use them, so toggling back (Coaster → Other → Coaster) restores
		// them instead of silently wiping the park. The Subject stage projects the
		// draft down to the relevant fields on write, so nothing stale publishes.
		function onType( value ) {
			const exclusive = isLogo.value || !RIDE_TYPES[ value ];
			let next;
			if ( exclusive ) {
				next = isType( value ) ? [] : [ value ];
			} else if ( isType( value ) ) {
				next = types.value.filter( ( t ) => t !== value );
			} else {
				next = types.value.filter( ( t ) => !!RIDE_TYPES[ t ] ).concat( value );
			}
			// Narrowing the kinds strands rides of a kind no longer claimed — the
			// photo no longer says it holds one. Rides of a kind still in scope, and
			// manual adds (which have no kind at all), survive untouched.
			const over = { types: next, type: next.length === 1 ? next[ 0 ] : null };
			const kept = ( props.draft.rides || [] ).filter( ( r ) =>
				!r.type || next.indexOf( r.type ) !== -1 );
			if ( kept.length !== ( props.draft.rides || [] ).length ) { over.rides = kept; }
			emitDraft( over );
		}
		function onParkChange( patch ) {
			const changedPark = JSON.stringify( props.draft.park ) !== JSON.stringify( patch.park );
			const over = {
				park: patch.park, parkUnknown: patch.parkUnknown,
				parkNone: !!patch.parkNone, country: patch.country
			};
			// Leaving "no park" invalidates the rides too: they were picked from a
			// wiki-wide search, not from whatever park is being chosen now. The
			// operator goes with them — it only ever came from a no-park stint pick.
			if ( changedPark || ( props.draft.parkNone && !patch.parkNone ) ) {
				over.rides = []; over.rideUnknown = false; over.operator = null;
			}
			emitDraft( over );
		}
		function onRideChange( patch ) {
			const over = { rides: patch.rides, rideUnknown: patch.rideUnknown };
			// A no-park search hit that Cargo places at a park: take the park with it
			// rather than publishing a blank park= we know how to fill. Clears
			// parkNone, which flips the ride step back to that park's roster — the
			// ride just picked is already in `rides`, so it survives the switch.
			if ( patch.adoptPark ) {
				over.park = patch.adoptPark;
				over.parkNone = false;
				over.parkUnknown = false;
			}
			// A former-name stint carries its operator (the showman of a travelling
			// spell). Always applied when present in the patch — null on a re-pick or
			// a linked-park stint — so a stale operator never survives a new choice.
			if ( 'operator' in patch ) { over.operator = patch.operator || null; }
			emitDraft( over );
		}
		function onCategoriesChange( categories ) {
			emitDraft( { categories: categories } );
		}
		function onCompanyChange( company ) {
			emitDraft( { company: company } );
		}

		// ── Collapse ─────────────────────────────────────────────────────────
		// A block is open while its question is unanswered, and stays open once
		// opened — the kinds multi-select, so closing on the first tick would
		// hide the second behind a Change. Only a new selection re-closes.
		const answered = computed( () => {
			const d = props.draft;
			return {
				type: types.value.length > 0,
				park: !!( ( d.park && d.park.page ) || d.parkUnknown || d.parkNone ),
				ride: !!( ( d.rides && d.rides.length ) || d.rideUnknown ),
				cat: !!( d.categories && d.categories.length ),
				company: !!( d.company && d.company.page )
			};
		} );
		const open = reactive( { type: true, park: true, ride: true, cat: true, company: true } );
		function reseedOpen() {
			const a = answered.value;
			open.type = !a.type; open.park = !a.park; open.ride = !a.ride; open.cat = !a.cat;
			open.company = !a.company;
		}
		reseedOpen();
		watch( () => props.selectionKey, reseedOpen );

		const typeAnswer = computed( () => types.value
			.map( ( t ) => labelOfType( t, isLogo.value ) ).filter( Boolean ).join( ' + ' ) );
		const companyAnswer = computed( () => {
			const c = props.draft.company;
			return ( c && ( c.name || c.page ) ) || '';
		} );
		const parkAnswer = computed( () => {
			const d = props.draft;
			if ( d.park && ( d.park.name || d.park.page ) ) { return d.park.name || d.park.page; }
			if ( d.parkNone ) { return 'No park'; }
			if ( d.parkUnknown ) { return 'Not sure where'; }
			return '';
		} );
		const rideAnswer = computed( () => {
			const d = props.draft;
			if ( d.rides && d.rides.length ) { return d.rides.map( ( r ) => r.name || r.page ).join( ', ' ); }
			if ( d.rideUnknown ) { return 'Not sure which'; }
			return '';
		} );
		const catAnswer = computed( () => ( props.draft.categories || [] ).join( ', ' ) );

		return {
			ATTRACTION_TYPES, WHOLE_PHOTO_TYPES, LOGO_TYPES, isLogo, isType, rideTypes, showPark, showRide,
			showCategories, showCompany, resolvedParkPage, onType, onParkChange, onRideChange, onCategoriesChange,
			onCompanyChange, open, typeAnswer, parkAnswer, rideAnswer, catAnswer, companyAnswer
		};
	}
} );
</script>
