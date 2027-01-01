<template>
	<div class="iw-parkpicker">
		<!-- Resolved selection -->
		<div v-if="park" class="iw-selected">
			<cdx-icon :icon="cdxIconCheck" class="iw-selected__tick"></cdx-icon>
			<span class="iw-selected__name">{{ park.page || park.name }}<span v-if="park.manual" class="iw-selected__new"> (new)</span></span>
			<button type="button" class="iw-linkbtn" @click="clearPark">Change</button>
		</div>

		<template v-else>
			<!-- Manual entry: adding a park that isn't in search. Replaces the
			     search UI while open (Back returns to it, discarding the entry). -->
			<div v-if="manualOpen" class="iw-manual iw-manual--stack">
				<cdx-text-input
					v-model="manualName"
					placeholder="Park name"
					@keydown.enter="commitManual"
				></cdx-text-input>
				<country-picker
					:country="manualCountry || null"
					placeholder="Country (optional)"
					@change="onManualCountry"
				></country-picker>

				<!-- The typed name already has a page, or other parks already hold
				     that name under disambiguated titles. Hard block either way: an
				     existing title would attach the photo to that page, and a name
				     already in use elsewhere leaves this park indistinguishable from
				     its namesakes. Add stays disabled until the contributor supplies
				     a distinct title that we've confirmed is free (we don't guess the
				     qualifier). -->
				<template v-if="collision">
					<cdx-message type="error" inline>
						<template v-if="variants.length">
							Another park is already named <strong>{{ collision }}</strong>:
							<template v-for="( v, i ) in variantsShown" :key="v"><code>{{ v }}</code>{{ variantSep( i ) }}</template><template v-if="variantsMore"> and others</template>.
							To keep them apart, give this one its own title, following the
						</template>
						<template v-else>
							A page named <strong>{{ collision }}</strong> already exists. To avoid
							attaching this photo to the wrong park, give it its own title, following the
						</template>
						<a :href="conventionUrl" target="_blank" rel="noopener">naming convention</a>.
						Add the country or the town in brackets, for example
						<code>{{ collision }} (USA)</code>.
					</cdx-message>
					<cdx-text-input
						v-model="manualPage"
						placeholder="Distinct page title"
						@keydown.enter="commitManual"
					></cdx-text-input>
				</template>

				<cdx-button
					:disabled="addDisabled"
					@click="commitManual"
				>{{ checking ? 'Checking…' : 'Add' }}</cdx-button>
				<div class="iw-altrow">
					<button type="button" class="iw-linkbtn" @click="openManual">Back to search</button>
				</div>
			</div>

			<!-- No park at all: a showman's / travelling ride, or a standalone
			     attraction. Distinct from "not sure where" — this is a positive
			     statement that there IS no park, so park= is left blank and the
			     ride step searches attractions wiki-wide instead of a roster. -->
			<div v-else-if="parkNone" class="iw-selected">
				<cdx-icon :icon="cdxIconCheck" class="iw-selected__tick"></cdx-icon>
				<span class="iw-selected__name">No park &mdash; travelling or standalone</span>
				<button type="button" class="iw-linkbtn" @click="toggleNoPark">Change</button>
			</div>

			<!-- Not sure where: capture a country if known, no park. -->
			<div v-else-if="parkUnknown" class="iw-unsure iw-unsure--stack">
				<country-picker
					:country="country"
					placeholder="Country (if you know it)"
					@change="onCountryPicked"
				></country-picker>
				<div class="iw-altrow">
					<button type="button" class="iw-linkbtn" @click="toggleUnsure">Back to search</button>
				</div>
			</div>

			<!-- Default: search for the park. -->
			<template v-else>
				<!-- GPS anchor suggestions -->
				<div v-if="suggestions.length" class="iw-suggestions">
					<span class="iw-suggestions__label">Taken near:</span>
					<button
						v-for="s in suggestions"
						:key="s.page"
						type="button"
						class="iw-linkbtn iw-suggestions__pick"
						@click="pickPark( { page: s.page, name: s.name } )"
					>
						<cdx-icon :icon="cdxIconMapPin"></cdx-icon> {{ s.name || s.page }}
					</button>
				</div>

				<!-- Type-to-search -->
				<cdx-lookup
					v-model:selected="lookupSel"
					:menu-items="menuItems"
					:menu-config="{ visibleItemLimit: 6 }"
					placeholder="Search for a park"
					@input="onInput"
					@update:selected="onSelect"
				>
					<template #no-results>No parks found.</template>
				</cdx-lookup>

				<!-- Escape hatches -->
				<div class="iw-altrow">
					<button type="button" class="iw-linkbtn" @click="openManual">This park isn't listed</button>
					<button v-if="allowNone" type="button" class="iw-linkbtn" @click="toggleNoPark">No park</button>
					<button type="button" class="iw-linkbtn" @click="toggleUnsure">I'm not sure where</button>
				</div>
			</template>
		</template>
	</div>
</template>

<script>
// Park resolution for the Subject cascade: a GPS anchor suggestion (via
// findNearbyParks on the photo's stashed EXIF), type-to-search (searchParks),
// manual entry (a red-link target), and the "not sure where → country"
// fallback. Emits a single `change` with the whole park slice; the stage owns
// assembly. Reads only — writes belong to publish.
const { defineComponent, ref, computed, watch } = require( 'vue' );
const { CdxLookup, CdxTextInput, CdxButton, CdxIcon, CdxMessage } = require( '@wikimedia/codex' );
const { cdxIconCheck, cdxIconMapPin } = require( './icons.json' );
const CountryPicker = require( './image-wizard-country-picker.vue' );
const api = require( './image-wizard-api.js' );

const DEBOUNCE_MS = 250;
// Existing "<name> (qualifier)" pages named in the namesake clash message, and
// how many are fetched to know whether there are more than that.
const VARIANTS_SHOWN = 3;
const VARIANTS_FETCH = VARIANTS_SHOWN + 1;

module.exports = exports = defineComponent( {
	name: 'ImageWizardParkPicker',
	components: { CdxLookup, CdxTextInput, CdxButton, CdxIcon, CdxMessage, CountryPicker },

	props: {
		gps:         { type: Object, default: null },   // { lat, lon } | null
		park:        { type: Object, default: null },   // { page, name, manual? } | null
		parkUnknown: { type: Boolean, default: false },
		parkNone:    { type: Boolean, default: false },
		// "No park" is meaningless for a photo OF a park — the cascade turns the
		// option off for that type.
		allowNone:   { type: Boolean, default: true },
		country:     { type: String, default: null }
	},

	emits: [ 'change' ],

	setup( props, { emit } ) {
		const suggestions = ref( [] );
		const menuItems   = ref( [] );
		const lookupSel   = ref( null );
		const manualOpen  = ref( false );
		const manualName  = ref( '' );
		const manualCountry = ref( '' );
		// Collision gate: `checking` while the existence query is in flight,
		// `collision` holds the clashing title once found, `manualPage` is the
		// contributor's distinct replacement title (kept separate from the display
		// name, which stays clean). `variants` is non-empty when the block came
		// from disambiguated namesakes ("Adventure Island (Southend)") rather than
		// the bare title itself existing — it only switches the wording; the gate
		// is identical.
		const checking    = ref( false );
		const collision   = ref( null );
		const variants    = ref( [] );
		const manualPage  = ref( '' );
		let lastResults = [];
		let debounce = null;

		const conventionUrl = ( window.mw && mw.util && mw.util.getUrl )
			? mw.util.getUrl( 'Coasterpedia:Manual of Style/Naming convention' )
			: '/wiki/Coasterpedia:Manual_of_Style/Naming_convention';

		// Editing the name after a clash was flagged invalidates that result —
		// drop it so the next Add re-checks the new name.
		watch( manualName, function () { collision.value = null; variants.value = []; } );

		// A repeated name can have many qualified pages, so only name a few —
		// enough to show the contributor what the name is already doing — and let
		// "and others" carry the rest.
		const variantsShown = computed( () => variants.value.slice( 0, VARIANTS_SHOWN ) );
		const variantsMore  = computed( () => variants.value.length > VARIANTS_SHOWN );
		// Separator between listed namesakes ("A, B and C"). Kept out of the
		// template so no bare "<" ends up in a text node.
		function variantSep( i ) {
			const n = variantsShown.value.length;
			if ( i >= n - 1 ) { return ''; }
			return ( i === n - 2 && !variantsMore.value ) ? ' and ' : ', ';
		}

		// `collision` always holds a title we have CONFIRMED is taken. Add stays
		// disabled while the page field still reads as that title, so the only way
		// past the gate is a genuinely different title — which commitManual then
		// re-checks before accepting. An existing title can never be committed.
		const addDisabled = computed( () => {
			if ( !manualName.value.trim() || checking.value ) { return true; }
			if ( !collision.value ) { return false; }
			const page = manualPage.value.trim();
			return !page || page === collision.value;
		} );

		// GPS anchor suggestions — fire when we have coordinates and no park yet.
		function loadSuggestions() {
			// Skip when a park is already resolved, when there's nothing to anchor on,
			// or when the contributor has said there is no park — the nearby-park
			// lookup is a wasted read in all three cases.
			if ( props.park || props.parkNone || !props.gps ) { suggestions.value = []; return; }
			api.findNearbyParks( props.gps.lat, props.gps.lon )
				.then( ( parks ) => {
					// Carry the display Name through when the read supplies one.
					// Rebuilding the row as { page } alone threw it away, so a park
					// picked from a GPS suggestion always stored name === page while
					// the same park picked from search kept its proper name.
					suggestions.value = ( parks || [] ).slice( 0, 3 )
						.map( ( p ) => ( { page: p.page, name: p.name || null } ) );
				} )
				.catch( () => { suggestions.value = []; } );
		}
		watch( () => [ props.gps, props.park, props.parkNone ], loadSuggestions, { immediate: true, deep: true } );

		function emitChange( over ) {
			emit( 'change', Object.assign(
				{
					park: props.park, parkUnknown: props.parkUnknown,
					parkNone: props.parkNone, country: props.country
				},
				over
			) );
		}

		function pickPark( p ) {
			emitChange( {
				park: { page: p.page, name: p.name || p.page },
				parkUnknown: false, parkNone: false, country: null
			} );
		}
		function clearPark() {
			lookupSel.value = null;
			emitChange( { park: null } );
		}

		// The context line under a search hit: where the park is, and — when the
		// search reached it through a name it has since lost — what it was called.
		function describe( r ) {
			const place = r.state ? r.state + ', ' + r.country : ( r.country || '' );
			if ( !r.formerName ) { return place || undefined; }
			const was = 'formerly ' + r.formerName;
			return place ? was + ' · ' + place : was;
		}

		function onInput( value ) {
			if ( debounce ) { clearTimeout( debounce ); }
			const q = ( value || '' ).trim();
			if ( q.length < 2 ) { menuItems.value = []; return; }
			debounce = setTimeout( () => {
				api.searchParks( q ).then( ( results ) => {
					lastResults = results || [];
					menuItems.value = lastResults.map( ( r ) => ( {
						value:       r.page,
						// Page title, not Name, is the park's unique identity: same-named
						// parks (e.g. the several "Fantawild Adventure"s) share a Name but
						// have distinct, disambiguated titles. Page-first here matches the
						// title/category logic, which already keys on park.page.
						label:       r.page || r.name,
						// State disambiguates same-named US parks in the list
						// (only ever set for USA), e.g. "Texas, USA" — state-first
						// to match how locations read elsewhere on the site.
						// A park reached through a name it no longer has leads with
						// that name: it is the only thing on the row that answers
						// what was typed, and without it the entry reads as an
						// unexplained result.
						description: describe( r )
					} ) );
				} ).catch( () => { menuItems.value = []; } );
			}, DEBOUNCE_MS );
		}
		function onSelect( value ) {
			if ( !value ) { return; }
			const hit = lastResults.find( ( r ) => r.page === value );
			pickPark( { page: value, name: ( hit && hit.name ) || value } );
		}

		// Commit a manual park with a distinct display name and page title. `page`
		// drives the category (autoCategories), the caption red-link (wlink) and the
		// title stem; `name` is what the contributor typed.
		function finishManual( name, page ) {
			emitChange( {
				park: { page: page, name: name, manual: true },
				parkUnknown: false,
				parkNone: false,
				country: manualCountry.value.trim() || null
			} );
			resetManualEntry();
			manualOpen.value = false;
		}

		function resetManualEntry() {
			manualName.value = '';
			manualCountry.value = '';
			manualPage.value = '';
			collision.value = null;
			variants.value = [];
			checking.value = false;
		}

		// Check a candidate title and either commit it or park the clash. A title
		// is free only if no page holds it AND no disambiguated namesake exists —
		// the bare "Adventure Island" is just as unusable when "Adventure Island
		// (Southend)" is the page that has it. Every title that reaches
		// finishManual has passed both checks — including the contributor's
		// replacement, which is checked exactly like the first attempt (a qualifier
		// can collide too: "Adventure Park (USA)" may already be taken, and being
		// qualified it normally has no namesakes of its own, so the gate
		// terminates). Re-flagging updates the message to name the new clash.
		function tryTitle( name, page ) {
			checking.value = true;
			Promise.all( [ api.pageExists( page ), api.findDisambiguations( page, VARIANTS_FETCH ) ] )
				.then( function ( res ) {
					const exists = res[ 0 ];
					const others = res[ 1 ] || [];
					checking.value = false;
					if ( exists || others.length ) {
						collision.value = page;
						// An existing page is the stronger message — only fall back to
						// the namesake wording when the title itself is free.
						variants.value = exists ? [] : others;
						manualPage.value = page; // the user qualifies it further
					} else {
						finishManual( name, page );
					}
				} );
		}

		function commitManual() {
			const name = manualName.value.trim();
			if ( !name ) { return; }
			// Second step: a clash was surfaced, so the page field is authoritative.
			// addDisabled has already ruled out "unchanged" and "empty"; whatever is
			// here is a real alternative, and it still has to survive the check.
			if ( collision.value ) {
				const page = manualPage.value.trim();
				if ( !page || page === collision.value ) { return; }
				tryTitle( name, page );
				return;
			}
			// First step: does the typed name itself already exist?
			tryTitle( name, name );
		}
		function onManualCountry( value ) { manualCountry.value = value || ''; }

		// The three escape hatches are mutually exclusive — a park is being typed in
		// by hand, explicitly absent, or explicitly unknown, never more than one.
		// Opening any one closes the others and resets whatever "completed" state
		// they had left behind.
		function openManual() {
			const next = !manualOpen.value;
			manualOpen.value = next;
			// Either direction starts the collision gate from a clean slate.
			collision.value = null;
			variants.value = [];
			manualPage.value = '';
			checking.value = false;
			if ( next ) {
				// Manual entry supersedes a "not sure where" / "no park" answer: clear
				// both flags so the photo is no longer counted as resolved, and drop the
				// country that belonged to the unsure flow.
				if ( props.parkUnknown || props.parkNone ) {
					emitChange( { park: null, parkUnknown: false, parkNone: false, country: null } );
				}
			} else {
				manualName.value = '';
				manualCountry.value = '';
			}
		}

		function toggleUnsure() {
			// "Not sure" supersedes an in-progress manual entry: close that panel and
			// discard anything typed there (including a pending collision prompt).
			manualOpen.value = false;
			resetManualEntry();
			emitChange( { park: null, parkUnknown: !props.parkUnknown, parkNone: false } );
		}

		// "No park" is a positive answer, not an absence of one: the ride step stays
		// open (searching attractions wiki-wide rather than a park roster) and park=
		// is deliberately left blank on the file page. Country goes with it — a
		// travelling ride has no fixed one.
		function toggleNoPark() {
			manualOpen.value = false;
			resetManualEntry();
			emitChange( {
				park: null, parkUnknown: false, parkNone: !props.parkNone, country: null
			} );
		}
		function onCountryPicked( value ) {
			emitChange( { country: value || null } );
		}

		return {
			suggestions, menuItems, lookupSel, manualOpen, manualName, manualCountry,
			checking, collision, variants, variantsShown, variantsMore, variantSep,
			manualPage, conventionUrl, addDisabled,
			pickPark, clearPark, onInput, onSelect, commitManual, onManualCountry,
			openManual, toggleUnsure, toggleNoPark, onCountryPicked, cdxIconCheck, cdxIconMapPin
		};
	}
} );
</script>
