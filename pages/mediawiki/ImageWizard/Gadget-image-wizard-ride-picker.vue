<template>
	<div class="iw-ridepicker">
		<!-- Not sure -->
		<div v-if="rideUnknown" class="iw-selected">
			<span class="iw-selected__name">Not sure which ride</span>
			<button type="button" class="iw-linkbtn" @click="clearAll">Change</button>
		</div>

		<template v-else>
			<!-- Chosen rides (multiple allowed) -->
			<div v-if="rides.length" class="iw-chiprow iw-ridepicker__chosen">
				<button
					v-for="r in rides"
					:key="r.page"
					type="button"
					class="t-facet"
					aria-pressed="true"
					:aria-label="'Remove ' + displayName( r )"
					@click="toggle( r )"
				>
					{{ displayName( r ) }}<span v-if="r.manual"> (new)</span>
					<span class="iw-ridepicker__remove" aria-hidden="true">×</span>
				</button>
			</div>

			<div v-if="loading" class="iw-ridelist__loading">
				<cdx-progress-bar :aria-label="'Loading rides'" inline></cdx-progress-bar>
			</div>

			<!-- Custom-ride entry. Shown either because the roster is empty (a
			     custom park, or a park with none of this type yet) — in which case
			     we drop straight here — or because the contributor chose "Other
			     ride" from a populated list. -->
			<div v-else-if="showManualEntry" class="iw-manual iw-manual--stack">
				<p v-if="noRidesToShow" class="iw-listbox__empty">No {{ typeNoun }} listed for this park yet. Add the one in your photo:</p>
				<cdx-text-input v-model="manualName" placeholder="Ride name" @keydown.enter="commitManual"></cdx-text-input>

				<!-- The typed name already has a page, or other attractions already
				     hold that name under disambiguated titles. Hard block either way:
				     committing it would attach the photo to that page, or make this
				     ride indistinguishable from its namesakes. Add stays disabled
				     until a distinct title is supplied and confirmed free (we don't
				     guess the qualifier). -->
				<template v-if="collision">
					<cdx-message type="error" inline>
						<template v-if="variants.length">
							Another attraction is already named <strong>{{ collision }}</strong>:
							<template v-for="( v, i ) in variantsShown" :key="v"><code>{{ v }}</code>{{ variantSep( i ) }}</template><template v-if="variantsMore"> and others</template>.
							To keep them apart, give this one its own title, following the
						</template>
						<template v-else>
							A page named <strong>{{ collision }}</strong> already exists. To avoid
							attaching this photo to the wrong attraction, give it its own title, following the
						</template>
						<a :href="conventionUrl" target="_blank" rel="noopener">naming convention</a>.
						<template v-if="parkPage">Usually that’s the park in brackets, for example
						<code>{{ collision }} ({{ parkPage }})</code>.</template>
						<template v-else>For a travelling ride, add the operator or showman, for example
						<code>{{ collision }} (Barnes)</code>.</template>
					</cdx-message>
					<cdx-text-input v-model="manualPage" placeholder="Distinct page title" @keydown.enter="commitManual"></cdx-text-input>
				</template>

				<cdx-button
					:disabled="addDisabled"
					@click="commitManual"
				>{{ checking ? 'Checking…' : 'Add' }}</cdx-button>

				<div class="iw-altrow">
					<button v-if="canBackToList" type="button" class="iw-linkbtn" @click="cancelManual">{{ backLabel }}</button>
					<button type="button" class="iw-linkbtn" @click="setUnsure">I'm not sure which ride</button>
				</div>
			</div>

			<!-- No-park mode: search every attraction of this type wiki-wide, rather
			     than one park's roster. Serves showman's / travelling rides and
			     standalone attractions. -->
			<div v-else-if="parkNone" class="iw-ridepicker__searchmode">
				<cdx-text-input
					v-model="search"
					class="iw-ridepicker__search"
					:placeholder="'Search all ' + typeNoun"
				></cdx-text-input>

				<div v-if="searching" class="iw-ridelist__loading">
					<cdx-progress-bar :aria-label="'Searching'" inline></cdx-progress-bar>
				</div>

				<div v-else-if="hits.length" class="iw-listbox">
					<template v-for="g in hitGroups" :key="g.key">
						<template v-if="g.items.length">
							<p v-if="g.label" class="iw-listbox__group">{{ g.label }}</p>
							<template v-for="r in g.items" :key="r.key || r.page">
								<button
									type="button"
									class="iw-listrow"
									:class="{ 'iw-listrow--selected': isSelected( r ), 'iw-listrow--former': r.formerName }"
									@click="toggleHit( r )"
								>
									<span class="iw-listrow__main">
										<span class="iw-listrow__name">{{ displayName( r ) }}</span>
										<!-- One context line (hitNote): a former-name stint shows its
										     era — the linked park it stood at, or the showman/operator
										     of a travelling spell — plus "now <current>" so it isn't
										     mistaken for a ride still running under that name. Only a
										     linked park (r.parkPage) is adoptable; a plain operator or
										     placeholder is shown but never adopted. -->
										<span v-if="hitNote( r )" class="iw-listrow__note">{{ hitNote( r ) }}</span>
									</span>
									<span class="iw-listrow__side">
										<span v-if="isSelected( r )" class="iw-listrow__tick">✓</span>
									</span>
								</button>

								<!-- Earlier owners. Only under a PRESENT row whose attraction has
								     past locations (r.hasPast), and only fetched when opened —
								     unless the search already listed some of them, when it is
								     fetched up front and offered only if it adds a spell (see
								     showStintToggle). It is a sibling of the row rather than a
								     control inside it because the row is itself a button. -->
								<button
									v-if="showStintToggle( r )"
									type="button"
									class="iw-linkbtn iw-stintbtn"
									:aria-expanded="isOpen( r ) ? 'true' : 'false'"
									@click="toggleStints( r )"
								>{{ stintToggleLabel( r ) }}</button>

								<template v-if="isOpen( r )">
									<div v-if="stintLoading[ r.page ]" class="iw-ridelist__loading">
										<cdx-progress-bar :aria-label="'Loading earlier owners'" inline></cdx-progress-bar>
									</div>
									<!-- A spell that merely restates where the ride stands today is
									     dropped in the Lua, so an attraction with past locations can
									     still open to nothing. -->
									<p v-else-if="!stintsFor( r ).length" class="iw-listbox__empty iw-listbox__empty--nested">
										No earlier owners recorded.
									</p>
									<button
										v-for="s in stintsFor( r )"
										:key="s.key"
										type="button"
										class="iw-listrow iw-listrow--former iw-listrow--nested"
										:class="{ 'iw-listrow--selected': isSelected( s ) }"
										@click="toggleHit( s )"
									>
										<span class="iw-listrow__main">
											<span class="iw-listrow__name">{{ displayName( s ) }}</span>
											<span v-if="hitNote( s )" class="iw-listrow__note">{{ hitNote( s ) }}</span>
										</span>
										<span class="iw-listrow__side">
											<span v-if="isSelected( s )" class="iw-listrow__tick">✓</span>
										</span>
									</button>
								</template>
							</template>
						</template>
					</template>

					<!-- The read hit its row cap, so this list is a partial answer.
					     Said out loud because the alternative reading — "my ride isn't
					     on the wiki" — leads somewhere costly: the contributor adds a
					     duplicate page for a ride that was there all along, just past
					     the cut. Inside the listbox, so it cannot break the empty-state
					     v-if chain below. -->
					<p v-if="hitsTruncated" class="iw-listbox__note">
						Too many {{ typeNoun }} match to list them all. Type more of the name.
					</p>
				</div>

				<p v-else-if="search.trim().length >= 2" class="iw-listbox__empty">
					No {{ typeNoun }} match &ldquo;{{ search.trim() }}&rdquo;.
				</p>
				<p v-else class="iw-listbox__empty">
					Type at least two characters to search, or add the ride below.
				</p>

				<div class="iw-altrow">
					<button type="button" class="iw-linkbtn" @click="openManualEntry">Add a new ride</button>
					<button type="button" class="iw-linkbtn" @click="setUnsure">I'm not sure</button>
				</div>
			</div>

			<!-- The roster list -->
			<template v-else>
				<!-- Search + sort -->
				<div class="iw-ridepicker__toolbar">
					<cdx-text-input
						v-model="search"
						class="iw-ridepicker__search"
						placeholder="Search rides"
					></cdx-text-input>
					<div class="t-segmented" role="group" aria-label="Sort rides">
						<button
							type="button"
							class="t-segmented__option"
							:aria-pressed="activeSort === 'distance'"
							:disabled="!hasGps"
							:title="hasGps ? 'Nearest first' : 'No GPS on this photo'"
							@click="setSort( 'distance' )"
						>Distance</button>
						<button
							type="button"
							class="t-segmented__option"
							:aria-pressed="activeSort === 'status'"
							@click="setSort( 'status' )"
						>Status</button>
						<button
							type="button"
							class="t-segmented__option"
							:aria-pressed="activeSort === 'alpha'"
							@click="setSort( 'alpha' )"
						>A&ndash;Z</button>
					</div>
				</div>

				<div class="iw-listbox">
					<template v-for="g in presentGroups" :key="g.key">
						<template v-if="g.items.length">
							<p class="iw-listbox__group">{{ g.label }}</p>
							<button
								v-for="r in g.items"
								:key="r.page"
								type="button"
								class="iw-listrow"
								:class="{ 'iw-listrow--selected': isSelected( r ) }"
								@click="toggle( r )"
							>
								<span class="iw-listrow__main">
									<span class="iw-listrow__name">{{ displayName( r ) }}</span>
									<span
										v-if="statusLabel( r )"
										class="t-status t-status--text"
										:class="'t-status--' + ( r.statusGroup || 'ended' )"
									>{{ statusLabel( r ) }}</span>
								</span>
								<span class="iw-listrow__side">
									<span v-if="hasGps" class="iw-listrow__dist">{{ distLabel( r ) }}</span>
									<span v-if="isSelected( r )" class="iw-listrow__tick">✓</span>
								</span>
							</button>
						</template>
					</template>

					<template v-if="formerlyRows.length">
						<p class="iw-listbox__group">Formerly here</p>
						<button
							v-for="r in formerlyRows"
							:key="r.page"
							type="button"
							class="iw-listrow iw-listrow--former"
							:class="{ 'iw-listrow--selected': isSelected( r ) }"
							@click="toggle( r )"
						>
							<span class="iw-listrow__main">
								<span class="iw-listrow__name">{{ displayName( r ) }}</span>
								<span class="iw-listrow__note">Relocated</span>
							</span>
							<span class="iw-listrow__side">
								<span v-if="isSelected( r )" class="iw-listrow__tick">✓</span>
							</span>
						</button>
					</template>

					<!-- Only reachable with a non-empty roster the search filtered out;
					     a genuinely empty roster routes to the custom-entry branch above. -->
					<p v-if="!presentRows.length && !formerlyRows.length" class="iw-listbox__empty">
						No {{ typeNoun }} here match &ldquo;{{ search.trim() }}&rdquo;.
					</p>
				</div>

				<div class="iw-altrow">
					<button type="button" class="iw-linkbtn" @click="openManualEntry">Other ride</button>
					<button type="button" class="iw-linkbtn" @click="setUnsure">I'm not sure</button>
				</div>
			</template>
		</template>
	</div>
</template>

<script>
// Ride resolution, gated behind a resolved park. Loads the roster
// (getRidesForPark) once per park, then filters/sorts client-side. Several
// attractions can be selected for one photo (e.g. a row of water slides), and
// they need not share a kind — `types` is a list, so a frame holding a coaster
// and the flat ride beside it can name both. With more than one kind in scope
// the list is split under a heading per kind (roster and no-park search alike),
// since one flat "At this park" run of sixty mixed rows is unreadable.
//
// Ordering (the Lua returns a base order; this re-orders per the chosen mode):
//   * Distance (default when the photo has GPS) — currently-present rides that
//     are photographable on-site now (operating / standing but not operating /
//     under construction / under refurbishment, i.e. status rank <= 4) sort
//     nearest-first by the ride's coordinate; those with NO coordinate sit at
//     the bottom of that group ("unknown"), still above in-storage/defunct/etc,
//     which keep the Lua status order. Formerly-present pinned to the bottom.
//   * Status — the Lua base order (status rank, then name).
//   * A–Z — name only, ignoring status.
// GPS uses the one photo passed down (the stage picks the first selected photo
// that has coordinates). Formerly-present rows are type-scoped when their type
// is known (from Module:ImageSubjects); untyped relocated rows are always shown.
const { defineComponent, ref, computed, watch, onMounted } = require( 'vue' );
const { CdxTextInput, CdxButton, CdxProgressBar, CdxMessage } = require( '@wikimedia/codex' );
const api = require( './image-wizard-api.js' );

const NOUNS = { coaster: 'coasters', ride: 'rides', 'water slide': 'water slides' };
const SEARCH_DEBOUNCE_MS = 250;
// Status ranks a contributor can photograph on-site now (mirrors the Lua ranks
// 1–4: operating, standing but not operating, under construction, under
// refurbishment). Only these are distance-ordered.
const PHOTOGRAPHABLE_MAX_RANK = 4;
// Existing "<name> (qualifier)" pages named in the namesake clash message, and
// how many are fetched to know whether there are more than that.
const VARIANTS_SHOWN = 3;
const VARIANTS_FETCH = VARIANTS_SHOWN + 1;

function isNum( n ) { return typeof n === 'number' && isFinite( n ); }

// Letters that carry no combining mark to strip, so NFD leaves them whole. The
// map is the accented letters actually reachable from European ride names —
// Nordic (ø, æ, ð, þ), Central European (ł, đ), German (ß) — plus the ligature
// œ. Expanding æ/œ/ß to two letters is safe here: the fold is only ever used
// for substring matching, never for display or as a key.
const FOLD_EXTRA    = { 'ø': 'o', 'æ': 'ae', 'œ': 'oe', 'ð': 'd', 'đ': 'd', 'þ': 'th', 'ß': 'ss', 'ł': 'l', 'ħ': 'h', 'ŧ': 't' };
const FOLD_EXTRA_RE = /[øæœðđþßłħŧ]/g;

// Search-fold a name: lower-case, then reduce every accented letter to its base
// so a contributor who cannot type the ride's diacritics still reaches it —
// "overs" finds "Översnurra", and a typed "Ö" still finds it too, since both
// sides of the comparison go through here. NFD splits a precomposed letter into
// base + combining mark, which the range drops; the rest come off the map above.
function fold( str ) {
	return String( str == null ? '' : str ).toLowerCase()
		.normalize( 'NFD' )
		.replace( /[\u0300-\u036f]/g, '' )
		.replace( FOLD_EXTRA_RE, ( c ) => FOLD_EXTRA[ c ] );
}

// Great-circle distance in km.
function haversineKm( lat1, lon1, lat2, lon2 ) {
	const R = 6371, rad = Math.PI / 180;
	const dLat = ( lat2 - lat1 ) * rad;
	const dLon = ( lon2 - lon1 ) * rad;
	const a = Math.sin( dLat / 2 ) ** 2 +
		Math.cos( lat1 * rad ) * Math.cos( lat2 * rad ) * Math.sin( dLon / 2 ) ** 2;
	return R * 2 * Math.atan2( Math.sqrt( a ), Math.sqrt( 1 - a ) );
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardRidePicker',
	components: { CdxTextInput, CdxButton, CdxProgressBar, CdxMessage },

	props: {
		parkPage:    { type: String, default: null },
		parkNone:    { type: Boolean, default: false },
		// The kinds in scope. Several, because one photo can hold a coaster and
		// the flat ride beside it; empty means no scope at all (every kind).
		types:       { type: Array, default: function () { return []; } },
		gps:         { type: Object, default: null },   // { lat, lon } | null
		rides:       { type: Array, default: function () { return []; } },
		rideUnknown: { type: Boolean, default: false }
	},

	emits: [ 'change' ],

	setup( props, { emit } ) {
		const roster     = ref( [] );
		const loading    = ref( false );
		const manualOpen = ref( false );
		const manualName = ref( '' );
		const search     = ref( '' );
		// No-park mode only: results of the wiki-wide attraction search. The roster
		// path filters `search` client-side; this one round-trips per query.
		const hits       = ref( [] );
		const searching  = ref( false );
		// "Earlier owners", per attraction page: which disclosures are open, the
		// spells fetched for each (cached — a page's past does not change while the
		// dialog is up), and which are in flight.
		const stintOpen    = ref( {} );
		const stints       = ref( {} );
		const stintLoading = ref( {} );
		// Collision gate for the "Other ride" flow: `checking` while the existence
		// query runs, `collision` holds the clashing title, `manualPage` is the
		// contributor's distinct replacement (kept apart from the display name).
		// `variants` is non-empty when the block came from disambiguated namesakes
		// ("The Smiler (Alton Towers)") rather than the bare title itself existing —
		// it only switches the wording; the gate is identical.
		const checking   = ref( false );
		const collision  = ref( null );
		const variants   = ref( [] );
		const manualPage = ref( '' );

		const conventionUrl = ( window.mw && mw.util && mw.util.getUrl )
			? mw.util.getUrl( 'Coasterpedia:Manual of Style/Naming convention' )
			: '/wiki/Coasterpedia:Manual_of_Style/Naming_convention';

		// Editing the name after a clash was flagged invalidates that result.
		watch( manualName, function () { collision.value = null; variants.value = []; } );

		// `collision` always holds a title we have CONFIRMED is taken. Add stays
		// disabled while the page field still reads as that title, so the only way
		// past the gate is a different title — which commitManual re-checks before
		// accepting. An existing title can never be committed.
		const addDisabled = computed( () => {
			if ( !manualName.value.trim() || checking.value ) { return true; }
			if ( !collision.value ) { return false; }
			const page = manualPage.value.trim();
			return !page || page === collision.value;
		} );

		// A repeated name can have dozens of qualified pages ("Wild Mouse (…)"), so
		// only name a few — enough to show the contributor what the name is already
		// doing — and let "and others" carry the rest.
		const variantsShown = computed( () => variants.value.slice( 0, VARIANTS_SHOWN ) );
		const variantsMore  = computed( () => variants.value.length > VARIANTS_SHOWN );
		// Separator between listed namesakes ("A, B and C"). Kept out of the
		// template so no bare "<" ends up in a text node.
		function variantSep( i ) {
			const n = variantsShown.value.length;
			if ( i >= n - 1 ) { return ''; }
			return ( i === n - 2 && !variantsMore.value ) ? ' and ' : ', ';
		}

		// Whether a roster/search row is in scope. An empty `types` scopes nothing.
		function inScope( t ) {
			return !props.types.length || props.types.indexOf( t ) !== -1;
		}
		// The noun for prose ("No coasters listed for this park yet"). One kind
		// keeps its own word; several collapse to "attractions", because listing
		// them ("No coasters or rides listed…") reads as a compound noun and gets
		// worse with three.
		const typeNoun = computed( () => {
			if ( props.types.length === 1 ) { return NOUNS[ props.types[ 0 ] ] || 'rides'; }
			return props.types.length ? 'attractions' : 'rides';
		} );
		// The list is only worth splitting by kind when more than one is in scope
		// — with a single kind every heading would say the same thing.
		const grouped = computed( () => props.types.length > 1 );
		function groupLabel( t ) {
			const noun = NOUNS[ t ] || 'rides';
			return noun.charAt( 0 ).toUpperCase() + noun.slice( 1 );
		}
		// Rows of one kind, in the order the parent computed. Kinds are walked in
		// the order the contributor picked them, so their first choice heads the
		// list; anything untyped (an Images-only custom ride) trails under "Other".
		function ofType( rows, t ) {
			return rows.filter( ( r ) => ( t === null ? !r.type : r.type === t ) );
		}
		function groupsFor( rows ) {
			if ( !grouped.value ) { return null; }
			const out = [];
			props.types.forEach( ( t ) => {
				const items = ofType( rows, t );
				if ( items.length ) { out.push( { key: t, label: groupLabel( t ), items: items } ); }
			} );
			const untyped = ofType( rows, null );
			if ( untyped.length ) { out.push( { key: '_untyped', label: 'Other', items: untyped } ); }
			return out;
		}

		const hasGps = computed( () => !!( props.gps && isNum( props.gps.lat ) && isNum( props.gps.lon ) ) );

		// Sort mode: default to Distance when GPS is available, else Status.
		// Tracks the last flip of GPS availability until the user overrides.
		const sortMode = ref( hasGps.value ? 'distance' : 'status' );
		const touched  = ref( false );
		watch( hasGps, ( now ) => { if ( !touched.value ) { sortMode.value = now ? 'distance' : 'status'; } } );
		const activeSort = computed( () => ( sortMode.value === 'distance' && !hasGps.value ) ? 'status' : sortMode.value );
		function setSort( mode ) {
			if ( mode === 'distance' && !hasGps.value ) { return; }
			touched.value = true;
			sortMode.value = mode;
		}

		// Distance (km) from the photo to a ride, or null when either lacks coords.
		function distKm( r ) {
			if ( !hasGps.value || !isNum( r.lat ) || !isNum( r.lon ) ) { return null; }
			return haversineKm( props.gps.lat, props.gps.lon, r.lat, r.lon );
		}
		function distLabel( r ) {
			const km = distKm( r );
			if ( km === null ) { return 'unknown'; }
			if ( km < 1 ) { return Math.round( km * 1000 ) + ' m'; }
			return ( Math.round( km * 10 ) / 10 ) + ' km';
		}
		function statusLabel( r ) {
			const s = r.status;
			if ( !s ) { return ''; }
			return s.charAt( 0 ).toUpperCase() + s.slice( 1 );
		}

		// Comparators.
		function nameOf( r ) { return ( r.name || r.page || '' ).toLowerCase(); }
		function cmpName( a, b ) {
			const an = nameOf( a ), bn = nameOf( b );
			return an < bn ? -1 : ( an > bn ? 1 : 0 );
		}
		function cmpStatusThenName( a, b ) {
			if ( a.statusRank !== b.statusRank ) { return a.statusRank - b.statusRank; }
			return cmpName( a, b );
		}

		const q = computed( () => fold( search.value.trim() ) );
		// Name AND page title, not `name || page`: where two rides at one park share
		// a name, the title is the only thing telling them apart — it is what
		// displayName falls back to showing, and filtering on the name alone meant
		// typing what you could see on screen ("opened 2008") emptied the list. The
		// wiki-wide search matches the title server-side for the same reason.
		function matchesSearch( r ) {
			if ( !q.value ) { return true; }
			return fold( r.name || '' ).indexOf( q.value ) !== -1 ||
				fold( r.page || '' ).indexOf( q.value ) !== -1;
		}

		const presentRows = computed( () => {
			const rows = roster.value.filter( ( r ) =>
				r.present && inScope( r.type ) && matchesSearch( r ) );
			const mode = activeSort.value;
			if ( mode === 'alpha' ) { return rows.slice().sort( cmpName ); }
			if ( mode === 'status' ) { return rows.slice().sort( cmpStatusThenName ); }
			// Distance: photographable-now group gets distance ordering, coordless
			// pinned to the bottom of that group; the rest keep the Lua order.
			const photo = rows.filter( ( r ) => r.statusRank <= PHOTOGRAPHABLE_MAX_RANK );
			const rest  = rows.filter( ( r ) => r.statusRank > PHOTOGRAPHABLE_MAX_RANK );
			const withCoord = photo.filter( ( r ) => distKm( r ) !== null )
				.sort( ( a, b ) => distKm( a ) - distKm( b ) );
			const noCoord = photo.filter( ( r ) => distKm( r ) === null ).sort( cmpStatusThenName );
			return withCoord.concat( noCoord, rest.sort( cmpStatusThenName ) );
		} );

		// Formerly-present: type-scoped when the row's type is known; untyped
		// relocated rows are kept regardless of the type filter. Always by name.
		const formerlyRows = computed( () => roster.value
			.filter( ( r ) => !r.present && ( !r.type || inScope( r.type ) ) && matchesSearch( r ) )
			.sort( cmpName ) );

		// The present band as bands to RENDER: one per kind when several kinds are
		// in scope, otherwise the single "At this park" band it has always been.
		// The formerly band is never split — it is small, and a relocated row's
		// kind is often unknown, so splitting it would mostly produce "Other".
		const presentGroups = computed( () => groupsFor( presentRows.value ) ||
			[ { key: '_all', label: 'At this park', items: presentRows.value } ] );
		// No-park hits carry their kind the same way roster rows do, so they split
		// identically. Unsplit they keep no heading at all, as before.
		const hitGroups = computed( () => groupsFor( hits.value ) ||
			[ { key: '_all', label: null, items: hits.value } ] );
		// The Lua sets this when a read hit its per-table row cap, so what came back
		// is a page of matches rather than all of them. It rides on the array the
		// api returns (see searchAttractions there), so it survives assignment here.
		const hitsTruncated = computed( () => !!hits.value.truncated );

		// Whether the park has ANY ride of this type — independent of the search
		// box (mirrors the present/formerly type filters, minus matchesSearch). An
		// empty roster (a custom park, or a real park with none of this type yet)
		// drops the UI straight to custom-ride entry; a non-empty roster the search
		// merely filtered to nothing stays in the list (with its "no match" note).
		function inType( r ) {
			if ( r.present ) { return inScope( r.type ); }
			return !r.type || inScope( r.type );
		}
		const hasAnyRides    = computed( () => roster.value.some( inType ) );
		// In no-park mode there is no roster to be empty — the search box is the
		// whole step, so the "empty roster falls through to custom entry" shortcut
		// must not fire, or it would skip the search entirely.
		const noRidesToShow  = computed( () => !props.parkNone && !loading.value && !hasAnyRides.value );
		const showManualEntry = computed( () => manualOpen.value || noRidesToShow.value );
		// A "Back" only makes sense when there is something behind the manual entry
		// (a roster list, or the no-park search), not when an empty roster makes
		// custom entry the whole step.
		const canBackToList  = computed( () => manualOpen.value && !noRidesToShow.value );
		const backLabel      = computed( () => ( props.parkNone ? 'Back to search' : 'Back to list' ) );

		// Same-named rides can't be told apart by name, so only the repeated ones
		// fall back to the full page title with its "(Park; opened YYYY)" suffix.
		// Unique names stay clean, since ride titles usually embed the park.
		//
		// Ambiguity is a property of the data in view, not of the current search,
		// so every source of rows feeds it — roster, no-park hits, stints, and the
		// already-picked rides. It counts distinct PAGES per name rather than
		// rows, because one page legitimately yields several rows in no-park mode
		// and those are told apart by their context line, not their title.
		const namePages = computed( () => {
			const map = {};
			const note = ( r ) => {
				const key = ( r.name || r.page || '' ).toLowerCase();
				if ( !key ) { return; }
				( map[ key ] || ( map[ key ] = {} ) )[ r.page ] = true;
			};
			roster.value.forEach( note );
			hits.value.forEach( note );
			Object.keys( stints.value ).forEach( ( p ) => ( stints.value[ p ] || [] ).forEach( note ) );
			props.rides.forEach( note );
			return map;
		} );
		function displayName( r ) {
			const key = ( r.name || r.page || '' ).toLowerCase();
			const pages = namePages.value[ key ];
			if ( r.name && pages && Object.keys( pages ).length > 1 ) { return r.page; }
			return r.name || r.page;
		}

		// No-park mode: a wiki-wide name search over the attraction tables, scoped
		// to the chosen type. Debounced, and only from two characters — the Cargo
		// read is a LIKE across three tables.
		let searchDebounce = null;
		function runSearch() {
			if ( searchDebounce ) { clearTimeout( searchDebounce ); }
			const q = search.value.trim();
			if ( !props.parkNone || q.length < 2 ) { hits.value = []; searching.value = false; return; }
			searching.value = true;
			searchDebounce = setTimeout( () => {
				api.searchAttractions( q, { types: props.types } )
					.then( ( results ) => { hits.value = results || []; } )
					.catch( () => { hits.value = []; } )
					.then( () => { searching.value = false; closeAllStints(); prefetchListed(); } );
			}, SEARCH_DEBOUNCE_MS );
		}

		// The spells an attraction passed through before its current one. A stint
		// that kept the ride's name is invisible to the search — its Name column is
		// empty, so nothing matches it — and pouring every hit's stints into the
		// results does not scale, so they are asked for one attraction at a time,
		// when the contributor opens the row. Kept once fetched: a page's past does
		// not change under us, and re-opening a row should not re-query.
		// Open state is keyed by page, but only the PRESENT row owns the
		// disclosure: a matched past stint shares that page and must not render
		// the list again beneath itself.
		function isOpen( r )     { return !!r.hasPast && !!stintOpen.value[ r.page ]; }
		// Stints the search already surfaced as rows of their own are left out,
		// or the same spell is listed twice.
		const hitKeys = computed( () => {
			const keys = {};
			hits.value.forEach( ( h ) => { if ( h.key ) { keys[ h.key ] = true; } } );
			return keys;
		} );
		function stintsFor( r )  {
			return ( stints.value[ r.page ] || [] ).filter( ( s ) => !hitKeys.value[ s.key ] );
		}
		// Pages the search already surfaced a past stint of. Their full past is
		// fetched up front (prefetchListed), so the toggle is offered only when it
		// holds a spell the results don't — never opened just to say "nothing new".
		const listedPastPages = computed( () => {
			const pages = {};
			hits.value.forEach( ( h ) => { if ( h.formerName ) { pages[ h.page ] = true; } } );
			return pages;
		} );
		function showStintToggle( r ) {
			if ( !r.hasPast ) { return false; }
			if ( !listedPastPages.value[ r.page ] ) { return true; }
			if ( stints.value[ r.page ] ) { return stintsFor( r ).length > 0; }
			// Still loading: hidden until it is known to add something. A failed
			// read has no cached list, so the toggle returns and retries on demand.
			return !stintLoading.value[ r.page ];
		}
		function fetchStints( page ) {
			if ( stints.value[ page ] || stintLoading.value[ page ] ) { return; }
			stintLoading.value = Object.assign( {}, stintLoading.value, { [ page ]: true } );
			api.getInstallations( page )
				.then( ( rows ) => {
					stints.value = Object.assign( {}, stints.value, { [ page ]: rows || [] } );
				} )
				// A failed read leaves the row with no cached list, so closing and
				// re-opening retries rather than showing an empty past forever.
				.catch( () => {} )
				.then( () => {
					stintLoading.value = Object.assign( {}, stintLoading.value, { [ page ]: false } );
				} );
		}
		// One read per page, capped: matched stints cluster on a few pages, and
		// anything past the cap keeps the plain on-demand toggle.
		const PREFETCH_MAX = 5;
		function prefetchListed() {
			hits.value
				.filter( ( h ) => h.hasPast && listedPastPages.value[ h.page ] )
				.slice( 0, PREFETCH_MAX )
				.forEach( ( h ) => fetchStints( h.page ) );
		}
		function closeAllStints() { stintOpen.value = {}; }
		function toggleStints( r ) {
			const page = r.page;
			const open = !stintOpen.value[ page ];
			stintOpen.value = Object.assign( {}, stintOpen.value, { [ page ]: open } );
			if ( open ) { fetchStints( page ); }
		}
		function stintToggleLabel( r ) {
			if ( stintLoading.value[ r.page ] ) { return 'Loading earlier owners…'; }
			return isOpen( r ) ? 'Hide earlier owners' : 'Earlier owners';
		}
		watch( search, runSearch );
		// Re-run on a type switch so the scope follows the cascade. Compared by
		// value: `types` is rebuilt on every cascade update, so watching the array
		// identity alone would re-search on edits that left the scope untouched.
		watch( () => props.types.join( '#' ), () => { if ( props.parkNone ) { runSearch(); } } );

		function loadRides() {
			// No-park mode has no park to build a roster from.
			if ( props.parkNone || !props.parkPage ) { roster.value = []; return; }
			loading.value = true;
			api.getRidesForPark( props.parkPage )
				.then( ( list ) => { roster.value = list || []; } )
				.catch( () => { roster.value = []; } )
				.then( () => { loading.value = false; } );
		}
		// Switching park — including into or out of no-park mode — invalidates the
		// search box, any in-progress custom-ride entry, and the roster.
		watch( () => [ props.parkPage, props.parkNone ], () => {
			search.value = '';
			hits.value = [];
			closeAllStints();
			manualOpen.value = false;
			resetManualEntry();
			loadRides();
		}, { immediate: true } );
		onMounted( () => { if ( !roster.value.length ) { loadRides(); } } );

		// Identity is the installation key when BOTH sides have one — several rows
		// can share a page (the ride as it stands today plus each past stint), and
		// only the key tells them apart. A stored entry with no key came from the
		// roster or a manual add, where the page IS the identity, so it falls back
		// to matching on page rather than never matching.
		function sameRide( x, r ) {
			return ( r.key && x.key ) ? x.key === r.key : x.page === r.page;
		}
		function isSelected( r ) {
			return props.rides.some( ( x ) => sameRide( x, r ) );
		}
		// The one context line under a no-park hit's name. For a past stint it reads
		// the era — the linked park it stood at, or its showman/operator — and
		// appends "now <current>" when the ride runs under a different name today. A
		// plain current hit falls back to its park/placeholder or status.
		//
		// A past stint says so in words ("formerly at …"), not only through the
		// greyed-out styling: one ride can appear both as it stands today and as a
		// past stint under the SAME name, where the showman is the only thing
		// telling the rows apart. "now <current>" already carries that when the
		// name changed too, so it isn't doubled up.
		//
		// `location` is the last resort before status: an attraction under the
		// newer convention has no park text, so without it a standalone ride's row
		// would read blank where a travelling one reads its showman.
		function hitNote( r ) {
			const bits = [];
			const past = !!r.formerName && !r.currentName;
			if ( r.parkPage ) { bits.push( ( past ? 'formerly at ' : 'at ' ) + ( r.park || r.parkPage ) ); }
			else if ( r.operator ) { bits.push( ( past ? 'formerly with ' : '' ) + r.operator ); }
			else if ( r.park ) { bits.push( r.park ); }
			else if ( r.location ) { bits.push( r.location ); }
			if ( r.formerName && r.currentName ) { bits.push( 'now ' + r.currentName ); }
			if ( !bits.length && statusLabel( r ) ) { bits.push( statusLabel( r ) ); }
			return bits.join( ' · ' );
		}
		function emitChange( over ) {
			emit( 'change', Object.assign( { rides: props.rides, rideUnknown: props.rideUnknown }, over ) );
		}
		// The picked entry carries the row's kind when the row had one. It is what
		// lets the cascade strand the right rides when a kind is unticked, and it
		// is absent on a manual add on purpose: with several kinds in scope, which
		// one a freshly typed name belongs to is a guess, and an untyped entry
		// survives every narrowing rather than being dropped on a wrong guess.
		function toggle( r ) {
			const entry = { page: r.page, name: r.name || r.page, manual: !!r.manual };
			if ( r.type ) { entry.type = r.type; }
			const next = isSelected( r ) ? props.rides.filter( ( x ) => !sameRide( x, r ) ) : props.rides.concat( entry );
			emitChange( { rides: next, rideUnknown: false } );
		}

		// A search hit from no-park mode. "No park" is the contributor's starting
		// assumption, not a verdict on the data: if Cargo says this attraction sits
		// at a real park page, that's better than blank, so adopt it (`adoptPark`)
		// and let the cascade fill the park in.
		//
		// Only `parkPage` — a genuine wikilink target — can be adopted. The `park`
		// display string is often a plain-text placeholder ("Stand alone") naming
		// no page; adopting one invents a park, then searches its non-existent
		// roster. Those hits stay park-less. Deselecting never adopts.
		//
		// Past stints add a per-installation identity: several rows can share a
		// page, so selection is keyed by `r.key`, and a stint's pick carries its
		// `operator` so a travelling-era photo is filed to that owner rather than
		// to wherever the ride sits today. A linked-park stint (a loan) still
		// adopts the park. `operator` is always sent, null included, so the
		// cascade clears a stale one on re-pick.
		function toggleHit( r ) {
			if ( isSelected( r ) ) {
				const next = props.rides.filter( ( x ) => !sameRide( x, r ) );
				// The operator belongs to a stint, so deselecting the stint that
				// carried it has to take it with it — otherwise the photo published an
				// `operator=` naming a showman for a ride that was no longer tagged.
				// Recomputed from what SURVIVES rather than simply nulled, so removing
				// one of two stint picks keeps the other's showman.
				const kept = next.find( ( x ) => x.operator );
				emitChange( { rides: next, rideUnknown: false, operator: ( kept && kept.operator ) || null } );
				return;
			}
			const entry = { page: r.page, name: r.name || r.page, manual: false };
			if ( r.key ) { entry.key = r.key; }
			if ( r.type ) { entry.type = r.type; }
			if ( r.operator ) { entry.operator = r.operator; }
			const over = { rides: props.rides.concat( entry ), rideUnknown: false, operator: r.operator || null };
			if ( r.parkPage ) { over.adoptPark = { page: r.parkPage, name: r.park || r.parkPage }; }
			emitChange( over );
		}
		// Add a manual ride with a distinct display name and page title. `page`
		// drives the attraction link/category and title stem; `name` is what the
		// contributor typed.
		function finishManual( name, page ) {
			toggle( { page: page, name: name, manual: true } );
			resetManualEntry();
			manualOpen.value = false;
		}
		function resetManualEntry() {
			manualName.value = '';
			manualPage.value = '';
			collision.value = null;
			variants.value = [];
			checking.value = false;
		}
		function cancelManual() {
			manualOpen.value = false;
			resetManualEntry();
		}
		// "Other ride" from a populated list — open a clean custom-entry form.
		function openManualEntry() {
			resetManualEntry();
			manualOpen.value = true;
		}
		// Check a candidate title and either commit it or park the clash. A title
		// is free only if no page holds it AND no disambiguated namesake exists —
		// the bare "The Smiler" is just as unusable when "The Smiler (Alton
		// Towers)" is the page that has it. Every title reaching finishManual has
		// passed both checks; the contributor's replacement is checked exactly like
		// the first attempt, since a qualified title can collide too (and, being
		// qualified, normally has no namesakes of its own, so the gate terminates).
		// Re-flagging updates the message to the new clash.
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
			// addDisabled has already ruled out "unchanged" and "empty".
			if ( collision.value ) {
				const page = manualPage.value.trim();
				if ( !page || page === collision.value ) { return; }
				tryTitle( name, page );
				return;
			}
			// First step: does the typed name itself already exist?
			tryTitle( name, name );
		}
		// Both drop every ride, so the operator — which only ever arrived with a
		// stint pick — goes with them rather than outliving the ride it described.
		function clearAll() { emitChange( { rides: [], rideUnknown: false, operator: null } ); }
		function setUnsure() { emitChange( { rides: [], rideUnknown: true, operator: null } ); }

		return {
			roster, loading, manualOpen, manualName, search, typeNoun,
			hits, searching,
			stintLoading, isOpen, stintsFor, showStintToggle, toggleStints, stintToggleLabel,
			checking, collision, variants, variantsShown, variantsMore, variantSep,
			manualPage, conventionUrl, addDisabled,
			noRidesToShow, showManualEntry, canBackToList, backLabel,
			hasGps, activeSort, setSort, distLabel, statusLabel, hitNote,
			presentRows, formerlyRows, presentGroups, hitGroups, hitsTruncated, displayName,
			isSelected, toggle, toggleHit, commitManual, cancelManual, openManualEntry, clearAll, setUnsure
		};
	}
} );
</script>
