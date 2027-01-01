<template>
	<div class="ab-root">

		<!-- Config loading state -->
		<div v-if="configLoading" class="ab-loading ab-loading--config">Loading…</div>
		<div v-else-if="configError" class="ab-error">{{ configError }}</div>

		<template v-else>

		<!-- mw-sticky-header-element is Citizen's contract for a page-level
		     sticky: the skin drives --header-offset-block-start on it, pushing
		     the bar down while its own sticky header is showing and animating
		     the move. Without the class the bar has to reserve that space as
		     permanent padding instead. -->
		<!-- role=status: the count is how a screen reader hears that a filter
		     change worked, so it is announced each time it changes. -->
		<div class="ab-hero mw-sticky-header-element" role="status">
			<p v-if="!resultsReady" class="ab-hero__count">Loading results…</p>
			<p v-else class="ab-hero__count">{{ resultTotal.toLocaleString() }}{{ grandTotal ? ' of ' + grandTotal.toLocaleString() : '' }} results<!--
				 The bar is sticky, so this shows however far down the reader
				 is. A spinner where motion is allowed, the word where it is not;
				 the list's aria-busy is what a screen reader hears.
				--><span v-if="resultsLoading" class="ab-hero__loading" aria-hidden="true"><span class="ab-hero__spinner"></span><span class="ab-hero__loading-text">Updating…</span></span></p>
		</div>

		<!-- Phone filter panel, on Citizen's dropdown model: the panel hangs off
		     the button that opened it with a gap on every side, tapping that
		     button again or anywhere outside dismisses it, and there is no close
		     button inside. The label does not change with open state —
		     aria-expanded carries that, and the panel's presence says the rest.
		     The badge is a different state: how much is filtered, which on a
		     phone is otherwise invisible while the panel is shut. -->
		<button
			ref="filterToggleEl"
			class="ab-mobile-filter-toggle"
			:aria-expanded="filtersOpen ? 'true' : 'false'"
			:aria-controls="panelId"
			:aria-label="activeFilterCount ? 'Filters (' + activeFilterCount + ' applied)' : 'Filters'"
			@click="filtersOpen = !filtersOpen"
		>Filters<span v-if="activeFilterCount" class="t-badge" aria-hidden="true">{{ activeFilterCount }}</span></button>

		<div class="ab-layout" :class="{ 'ab-layout--filters-open': filtersOpen, 'ab-layout--filters-collapsed': filtersCollapsed }">

			<!-- Sidebar filters -->
			<aside
				:id="panelId"
				ref="filterPanelEl"
				class="ab-sidebar"
				tabindex="-1">
				<!-- The chips under the toolbar name every filter this counts, and
				     each is a button that removes one, so the badge is a scanning
				     aid rather than the only report of what is on. Hidden from
				     assistive tech for that reason: the chips say it better. -->
				<div class="ab-sidebar__header">
					<span class="ab-sidebar__title">Filters</span>
					<span v-if="activeFilterCount" class="t-badge" aria-hidden="true">{{ activeFilterCount }}</span>
					<!-- Desktop only (the header is hidden on a phone). Gives the rows
					     the width of the sidebar; the Filters button at the end of
					     the toolbar brings it back. -->
					<button
						class="ab-sidebar__hide"
						:aria-controls="panelId"
						aria-expanded="true"
						@click="setFiltersCollapsed( true )"
					>Hide</button>
				</div>

				<template v-for="f in config.filters" :key="filterKey( f )">

					<!-- Status. Filtering BY status is not a status, so it reads as
					     an ordinary group here rather than borrowing the lifecycle
					     colours -- those stay reserved for the .t-status pill in
					     the row. No "All" option: nothing ticked already means all,
					     and the group head carries its own Clear. -->
					<ab-filter-group
						v-if="f.type === 'status'"
						label="Status"
						:options="statusOptions"
						:pending="!optionsReady"
						:model-value="statusSelection"
						@update:model-value="setStatusSelection">
					</ab-filter-group>

					<!-- Country filter (special case) -->
					<template v-else-if="f.type === 'country'">
						<ab-filter-group
							label="Country"
							:options="countryOptions"
							:pending="!optionsReady"
							v-model="filters.countries"
							:searchable="true">
						</ab-filter-group>

						<div v-if="filters.countries.length > 0 && config.pastLocations" class="ab-location-filter">
							<div class="ab-location-filter__head">Location</div>
							<div class="ab-location-filter__options">
								<div class="ab-location-filter__row">
									<cdx-radio v-model="filters.locationFilter" input-value="both" name="location-filter">Both</cdx-radio>
									<span v-if="locationCounts" class="ab-location-filter__count">{{ locationCounts.both.toLocaleString() }}</span>
								</div>
								<div class="ab-location-filter__row">
									<cdx-radio v-model="filters.locationFilter" input-value="current" name="location-filter">Current only</cdx-radio>
									<span v-if="locationCounts" class="ab-location-filter__count">{{ locationCounts.current.toLocaleString() }}</span>
								</div>
								<div class="ab-location-filter__row">
									<cdx-radio v-model="filters.locationFilter" input-value="formerly" name="location-filter">Formerly only</cdx-radio>
									<span v-if="locationCounts" class="ab-location-filter__count">{{ locationCounts.formerly.toLocaleString() }}</span>
								</div>
							</div>

							<!-- A caveat on the choice directly above it, so it sits
							     below that answer rather than floating over the
							     results it does not describe. -->
							<p v-if="filters.locationFilter === 'formerly'" class="ab-formerly-note">
								Status filters apply to each attraction's current status, not its status while in the selected {{ filters.countries.length === 1 ? 'country' : 'countries' }}.
							</p>
						</div>

						<ab-filter-group
							v-if="stateOptions.length > 0"
							label="State"
							:options="stateOptions"
							v-model="filters.states"
							:searchable="true">
						</ab-filter-group>
					</template>

					<!-- Travelling. Module:Travelling's rule rather than a column,
					     so a single tick: on narrows to travelling attractions,
					     off is everything. -->
					<ab-filter-group
						v-else-if="f.type === 'travelling'"
						:label="f.label || 'Travelling'"
						:options="travellingOptions( f )"
						:start-collapsed="!!f.collapsed"
						:model-value="filters.travelling ? [ 'travelling' ] : []"
						@update:model-value="val => { filters.travelling = val.length > 0; }">
					</ab-filter-group>

					<!-- Moved: whether it has ever stood anywhere else. Two ticks
					     that behave as a choice: ticking one clears the other, and
					     neither is no filter. -->
					<ab-filter-group
						v-else-if="f.type === 'moved'"
						:label="f.label || 'Location history'"
						:options="movedOptions()"
						:start-collapsed="!!f.collapsed"
						:model-value="filters.moved ? [ filters.moved ] : []"
						@update:model-value="val => { filters.moved = val.find( v => v !== filters.moved ) || ''; }">
					</ab-filter-group>

					<!-- Photo: whether the list shows a photo for it. Moved's shape,
					     a choice of two where neither is no filter. Both ways round
					     on purpose: "Without a photo" is how an editor finds the
					     gaps. -->
					<ab-filter-group
						v-else-if="f.type === 'photo'"
						:label="f.label || 'Photo'"
						:options="photoOptions()"
						:start-collapsed="!!f.collapsed"
						:model-value="filters.photo ? [ filters.photo ] : []"
						@update:model-value="val => { filters.photo = val.find( v => v !== filters.photo ) || ''; }">
					</ab-filter-group>

					<!-- Product block: Manufacturer -> Product -> Variant.
					     Three ordinary list filters presented as one cascade. The
					     first two always show, because a manufacturer only narrows
					     the product list and plenty of readers arrive knowing the
					     product and not its maker. Variant is hidden until exactly
					     one product is picked -- the module returns no options
					     until then, because "No. 1" or "48" says nothing across
					     products. -->
					<template v-else-if="f.type === 'product'">
						<template v-for="sub in ( f.subFilters || [] )" :key="sub.argKey">
							<ab-filter-group
								v-if="showProductLevel( sub )"
								:label="sub.label"
								:options="listOptions[ sub.argKey ] || []"
								:pending="!optionsReady"
								:model-value="filters.listFilters[ sub.argKey ] || []"
								:searchable="sub.searchable !== false"
								:start-collapsed="!!sub.collapsed"
								@update:model-value="val => setProductLevel( sub, val )">
							</ab-filter-group>
						</template>
					</template>

					<!-- List filter -->
					<ab-filter-group
						v-else-if="f.type === 'list'"
						:label="f.label"
						:options="listOptions[ f.argKey || f.columns[0].toLowerCase() ] || []"
						:pending="!optionsReady"
						:model-value="filters.listFilters[ f.argKey || f.columns[0].toLowerCase() ] || []"
						:searchable="f.searchable !== false"
						:start-collapsed="!!f.collapsed"
						:has-history="!!f.historyType && ( filters.listFilters[ f.argKey || f.columns[0].toLowerCase() ] || [] ).length > 0"
						:history-mode="filters.historyModes[ f.argKey || f.columns[0].toLowerCase() ] || 'both'"
						:history-counts="historyModeCountsData[ f.argKey || f.columns[0].toLowerCase() ] || null"
						@update:model-value="val => { filters.listFilters[ f.argKey || f.columns[0].toLowerCase() ] = val; if ( val.length === 0 ) delete filters.historyModes[ f.argKey || f.columns[0].toLowerCase() ]; }"
						@update:history-mode="val => filters.historyModes[ f.argKey || f.columns[0].toLowerCase() ] = val">
					</ab-filter-group>

					<!-- Before the first options: the range filter's head and the
					     histogram's space, so the panel does not grow when they
					     arrive. -->
					<div
						v-else-if="f.type === 'range' && !optionsReady"
						class="ab-range-filter ab-range-filter--pending"
						:class="{ 'ab-range-filter--collapsed': f.collapsed }"
						aria-hidden="true">
						<div class="ab-filter-group__head"><span class="ab-filter-group__label">{{ f.label }}</span></div>
						<div v-if="!f.collapsed" class="ab-range-filter__body"><span class="ab-pending-block"></span></div>
					</div>

					<!-- Range filter (hidden when no data in table) -->
					<ab-range-filter
						v-else-if="f.type === 'range' && optionsReady && rangeHasData( f )"
						:label="f.label"
						:metric-unit="f.unitSuffix || null"
						:unit-pref="unitPref"
						:min="rawMin( f )"
						:max="rawMax( f )"
						:histogram="rangeHistogram( f )"
						:start-collapsed="!!f.collapsed"
						v-model="filters.rangeFilters[ f.column.toLowerCase() ]">
					</ab-range-filter>

				</template>
			</aside>

			<!-- Results panel -->
			<div class="ab-results-panel">

				<div class="ab-toolbar">
					<cdx-text-input
						v-model="filters.nameSearch"
						:placeholder="searchConfig?.placeholder || 'Search…'"
						aria-label="Search this list"
						class="ab-toolbar__search">
					</cdx-text-input>

					<div class="ab-toolbar__sort">
						<cdx-select
							v-model:selected="filters.sort"
							:menu-items="sortOptions">
						</cdx-select>
					</div>

					<!-- List or photos: the same results drawn two ways, so a switch
					     in place rather than a page load. Not a filter, so it is
					     not in the chips or the badge. -->
					<div class="t-segmented ab-toolbar__view" role="group" aria-label="View">
						<button
							v-for="opt in viewOptions"
							:key="opt.value"
							class="t-segmented__option"
							:aria-pressed="view === opt.value ? 'true' : 'false'"
							@click="view = opt.value"
						>{{ opt.label }}</button>
					</div>

					<button
						v-if="filtersCollapsed"
						ref="filterShowEl"
						class="ab-filters-show"
						:aria-controls="panelId"
						aria-expanded="false"
						:aria-label="activeFilterCount ? 'Show filters (' + activeFilterCount + ' applied)' : 'Show filters'"
						@click="setFiltersCollapsed( false )"
					>Filters<span v-if="activeFilterCount" class="t-badge" aria-hidden="true">{{ activeFilterCount }}</span></button>
				</div>

				<!-- Search scope. A follow-up to the box above it, so it sits below
				     the box rather than inside a panel of its own -- and it is one
				     of three, so a segmented control rather than facets. -->
				<div v-if="searchScopeOptions.length" class="ab-match-scope">
					<span class="ab-match-scope__label">Match</span>
					<div class="t-segmented" role="group" aria-label="Match current or former names and locations">
						<button
							v-for="opt in searchScopeOptions"
							:key="opt.value"
							class="t-segmented__option"
							:aria-pressed="filters.searchScope === opt.value"
							@click="setSearchScope( opt.value )"
						>{{ opt.label }}<span class="ab-match-scope__count">{{ opt.count.toLocaleString() }}</span></button>
					</div>
				</div>

						<div v-if="error" class="ab-error">{{ error }} <button class="ab-error__retry" @click="retryLoad">Retry</button></div>

				<!-- Active filter chips: a facet that is on, and clicking it turns
				     it off. One control, not a chip wrapped round a button.
				     "Clear all" closes the row — the same job as a chip, done to
				     all of them at once, so it belongs beside the things it
				     clears rather than in a panel header the phone layout hides.
				     It stays a text button: turning off one filter and turning
				     off every filter must not look like the same control.
				     The row is gated on hasActiveFilters, not on the chip count,
				     because a bare search term produces no chip and still needs
				     something to clear it. -->
				<div v-if="hasActiveFilters" class="ab-active-chips">
					<button
						v-for="chip in activeChips"
						:key="chip.key"
						class="t-facet"
						aria-pressed="true"
						:aria-label="'Remove filter: ' + chip.label"
						@click="removeChip( chip )"
					>{{ chip.label }}<span class="ab-active-chip__remove" aria-hidden="true">×</span></button>

					<button class="ab-active-chips__clear" @click="clearAll">Clear all</button>
				</div>

				<!-- For someone who can fill the gaps, how many there are here and a
				     way to see only those. Photos view only: that is where the gaps
				     show. -->
				<p v-if="gapNote" class="ab-gap-note">
					{{ gapNote.missing.toLocaleString() }} of these {{ gapNote.total.toLocaleString() }} have no photo yet.
					<button class="ab-gap-note__show" @click="filters.photo = 'no'">Show only those</button>
				</p>

				<!-- Photos view. Its own container rather than a modifier on the
				     list: the list is a framed subgrid from 46rem, and a card is a
				     frame that cannot sit inside another. Same reload treatment. -->
				<div
					v-if="view === 'photos'"
					class="ab-cards"
					:class="{ 'ab-cards--loading': resultsLoading }"
					:aria-busy="resultsLoading ? 'true' : 'false'">
					<template v-if="!resultsReady">
						<div v-for="n in 8" :key="n" class="ab-card ab-card--pending" aria-hidden="true">
							<div class="ab-card__photo"></div>
							<div class="ab-card__body">
								<span class="ab-pending-line ab-pending-line--title"></span>
								<span class="ab-pending-line"></span>
							</div>
						</div>
					</template>
					<div v-else-if="resultsLoading && !results.length" class="ab-loading">Loading…</div>
					<template v-else>
						<ab-result-card
							v-for="item in results"
							:key="item.pageTitle"
							:item="item"
							:stat-columns="statColumns"
							:sort-key="sortField"
							:can-upload="canUpload"
							:pending="pendingUploads.has( item.pageTitle )"
							@add="addPhoto">
						</ab-result-card>
						<div v-if="results.length === 0" class="ab-no-results">
							{{ config.noResultsText || 'Nothing matches these filters.' }}
						</div>
					</template>
				</div>

				<!-- A later query keeps the rows it is replacing, so the list does not
				     collapse to one line and back on every filter change. -->
				<div
					v-else
					class="ab-results-list"
					:class="{
						'ab-results-list--loading': resultsLoading,
						'ab-results-list--no-stats': !statColumns.length,
						'ab-results-list--many-stats': statColumns.length > 3
					}"
					:style="{ '--ab-stat-count': statColumns.length || null }"
					:aria-busy="resultsLoading ? 'true' : 'false'">

					<!-- Column headings. Shown only once the list is wide enough for
					     columns; the card has none, and the sort menu above stays the
					     way in there and for any sort without a column. A heading
					     sets the same filters.sort the menu does. -->
					<div v-if="resultsReady && results.length" class="ab-results-head">
						<span class="ab-results-head__img"></span>
						<span class="ab-results-head__name">
							<button
								class="ab-results-head__sort"
								:class="{ 'ab-results-head__sort--on': sortField === 'name' }"
								:aria-label="sortButtonLabel( 'Name', 'name' )"
								@click="sortByColumn( 'name', 'asc' )"
							>Name<span v-if="sortField === 'name'" class="ab-results-head__arrow" aria-hidden="true">{{ sortArrow }}</span></button>
						</span>
						<span class="ab-results-head__chips"></span>
						<span class="ab-results-head__status">Status</span>
						<span v-for="col in statColumns" :key="col.key" class="ab-results-head__num">
							<button
								v-if="col.sortable"
								class="ab-results-head__sort"
								:class="{ 'ab-results-head__sort--on': sortField === col.key }"
								:aria-label="sortButtonLabel( col.label, col.key )"
								@click="sortByColumn( col.key, 'desc' )"
							><span v-if="sortField === col.key" class="ab-results-head__arrow" aria-hidden="true">{{ sortArrow }}</span>{{ col.label }}</button>
							<template v-else>{{ col.label }}</template>
						</span>
						<span class="ab-results-head__num ab-results-head__year">
							<button
								v-if="yearSortable"
								class="ab-results-head__sort"
								:class="{ 'ab-results-head__sort--on': sortField === 'opened' }"
								:aria-label="sortButtonLabel( 'Opened', 'opened' )"
								@click="sortByColumn( 'opened', 'asc' )"
							><span v-if="sortField === 'opened'" class="ab-results-head__arrow" aria-hidden="true">{{ sortArrow }}</span>Opened</button>
							<template v-else>Opened</template>
						</span>
					</div>

					<!-- First load only: rows of the right height, so the page has
					     its shape before the results arrive to fill it. -->
					<template v-if="!resultsReady">
						<div v-for="n in 6" :key="n" class="ab-result-row ab-result-row--pending" aria-hidden="true">
							<div class="ab-result-row__img"></div>
							<div class="ab-result-row__ident">
								<span class="ab-pending-line ab-pending-line--title"></span>
								<span class="ab-pending-line"></span>
							</div>
						</div>
					</template>
					<div v-else-if="resultsLoading && !results.length" class="ab-loading">Loading…</div>
					<template v-else>
						<ab-result-row
							v-for="item in results"
							:key="item.pageTitle"
							:item="item"
							:stat-columns="statColumns"
							:sort-key="sortField">
						</ab-result-row>
						<div v-if="results.length === 0" class="ab-no-results">
							{{ config.noResultsText || 'Nothing matches these filters.' }}
						</div>
					</template>
				</div>

				<!-- Kept through a reload (DR-007 4.4). Unmounting it meant the page
				     button the reader had just clicked vanished under the cursor.
				     The active page follows currentPage at once - that is the
				     control's own selection, not fetched data - while the total
				     holds its last good value. aria-busy stays on the list alone,
				     so a reload is announced once. -->
				<div
					v-if="pageCount > 1"
					class="ab-pagination"
					:class="{ 'ab-pagination--loading': resultsLoading }">
					<span class="ab-pagination__info">
						Showing {{ paginationStart }}–{{ paginationEnd }} of {{ resultTotal.toLocaleString() }}
					</span>
					<div class="ab-pagination__btns">
						<cdx-button :disabled="currentPage === 1" weight="quiet" @click="currentPage--">‹</cdx-button>
						<button
							v-for="pg in pageButtons"
							:key="pg"
							class="ab-page-btn"
							:class="{ 'ab-page-btn--active': pg === currentPage }"
							:disabled="pg === '…'"
							@click="pg !== '…' && ( currentPage = pg )"
						>{{ pg }}</button>
						<cdx-button :disabled="currentPage === pageCount" weight="quiet" @click="currentPage++">›</cdx-button>
					</div>
				</div>

			</div>
		</div>

		</template>
	</div>
</template>

<script>
const { defineComponent, ref, reactive, computed, watch, onMounted, onUnmounted, nextTick } = require( 'vue' );
const { CdxTextInput, CdxSelect, CdxButton, CdxRadio } = require( '@wikimedia/codex' );
const { fetchConfig, fetchOptions, fetchResults, listFiltersOf, listKey } = require( './attraction-browser-api.js' );
const AbFilterGroup = require( './attraction-browser-filter-group.vue' );
const AbRangeFilter = require( './attraction-browser-range-filter.vue' );
const AbResultRow   = require( './attraction-browser-result-row.vue' );
const AbResultCard  = require( './attraction-browser-result-card.vue' );

// 24 rather than 25 so the Photos grid ends on a full row at two, three, four
// or six columns. The list uses the same pages, so switching view keeps them.
const PAGE_SIZE   = 24;
// Typing only. A click (a tick, a sort, a page) is one decision and fires at
// once; waiting after it read as "is it doing anything", and pushed the loading
// feedback past the point where the answer was nearly back (DR-007 §4.4).
const DEBOUNCE_MS = 350;

// ---------------------------------------------------------------------------
// Unit conversion helpers (for range filter display bounds)
// ---------------------------------------------------------------------------

function getUnitPref() {
	return mw.cookie.get( 'unitsPref', '' ) || 'default';
}

// ---------------------------------------------------------------------------
// Filter state initialisation from URL params
// ---------------------------------------------------------------------------

function parseUrlParams( config ) {
	const params = new URLSearchParams( window.location.search );

	const listFilters = {};
	for ( const f of listFiltersOf( config ) ) {
		const key = listKey( f );
		listFilters[ key ] = params.getAll( key ).map( v => v.toLowerCase() );
	}

	const rangeFilters = {};
	for ( const f of ( config.filters || [] ) ) {
		if ( f.type !== 'range' ) continue;
		const key = f.column.toLowerCase();
		rangeFilters[ key ] = {
			min: params.get( key + '_min' ) ? Number( params.get( key + '_min' ) ) : null,
			max: params.get( key + '_max' ) ? Number( params.get( key + '_max' ) ) : null,
		};
	}

	const historyModes = {};
	for ( const f of listFiltersOf( config ) ) {
		if ( !f.historyType ) continue;
		const key = listKey( f );
		const val = params.get( key + '_history' );
		if ( val === 'current' || val === 'formerly' ) {
			historyModes[ key ] = val;
		}
	}

	return {
		status:         new Set( ( params.get( 'status' ) || '' ).split( ',' ).filter( Boolean ) ),
		countries:      params.getAll( 'country' ),
		states:         params.getAll( 'state' ),
		nameSearch:     params.get( 'q' ) || '',
		historyModes,
		locationFilter: params.get( 'loc' ) || 'both',
		// Whether a hit on a former name or a former location counts. Separate
		// from locationFilter: that one answers "which country", this one answers
		// "which of the things this ride has been called and been part of".
		searchScope:    params.get( 'qmatch' ) || 'both',
		// Module:Travelling's rule. From the sidebar where the config has a
		// `travelling` filter, or from a country page's link either way.
		travelling:     params.get( 'travelling' ) === '1',
		// Has it ever stood anywhere else: 'yes', 'no', or '' for either. A year
		// page links here for its new ('no') and moved ('yes') attractions.
		moved:          [ 'yes', 'no' ].includes( params.get( 'moved' ) ) ? params.get( 'moved' ) : '',
		// Whether the list shows a photo for it: 'yes', 'no', or '' for either.
		photo:          [ 'yes', 'no' ].includes( params.get( 'photo' ) ) ? params.get( 'photo' ) : '',
		// A shared link that carries a query but no explicit sort is a search, and
		// should open ranked the way the search box would have left it.
		sort:           params.get( 'sort' ) ||
		                ( ( params.get( 'q' ) || '' ).trim() ? 'relevance-desc' : 'name-asc' ),
		listFilters,
		rangeFilters,
	};
}

// `view` rides along so a shared link opens the way it was being read. It is
// not a filter, so countFilters skips it.
function buildUrlParams( filters, view ) {
	const p = new URLSearchParams();
	if ( view === 'photos' ) p.set( 'view', 'photos' );
	if ( filters.status.size > 0 ) p.set( 'status', [ ...filters.status ].join( ',' ) );
	filters.countries.forEach( v => p.append( 'country', v ) );
	filters.states.forEach( v => p.append( 'state', v ) );
	if ( filters.nameSearch ) p.set( 'q', filters.nameSearch );
	Object.entries( filters.historyModes ).forEach( ( [ key, val ] ) => {
		if ( val && val !== 'both' ) p.set( key + '_history', val );
	} );
	if ( filters.locationFilter && filters.locationFilter !== 'both' ) p.set( 'loc', filters.locationFilter );
	if ( filters.travelling ) p.set( 'travelling', '1' );
	if ( filters.moved ) p.set( 'moved', filters.moved );
	if ( filters.photo ) p.set( 'photo', filters.photo );
	if ( filters.nameSearch && filters.searchScope && filters.searchScope !== 'both' ) {
		p.set( 'qmatch', filters.searchScope );
	}
	if ( filters.sort !== 'name-asc' ) p.set( 'sort', filters.sort );
	for ( const [ key, values ] of Object.entries( filters.listFilters || {} ) ) {
		values.forEach( v => p.append( key, v ) );
	}
	for ( const [ key, range ] of Object.entries( filters.rangeFilters || {} ) ) {
		if ( range.min !== null ) p.set( key + '_min', range.min );
		if ( range.max !== null ) p.set( key + '_max', range.max );
	}
	return p;
}

// ---------------------------------------------------------------------------
// Sort options (built from config after it loads)
// ---------------------------------------------------------------------------

// `searching` adds the relevance option, which only exists while there is a
// query to be relevant to. Offering it against an empty box would be a sort that
// silently does nothing, and leaving it selected after the box is cleared would
// be worse — so the caller drops it and the Lua falls back to the name sort.
function buildSortOptions( config, searching ) {
	const opts = [];
	if ( searching ) {
		opts.push( { value: 'relevance-desc', label: 'Best match' } );
	}
	opts.push(
		{ value: 'name-asc',  label: 'Name (A–Z)' },
		{ value: 'name-desc', label: 'Name (Z–A)' }
	);
	for ( const f of ( config.filters || [] ) ) {
		if ( f.type !== 'range' || !f.sort ) continue;
		const key = f.column.toLowerCase();
		opts.push( { value: key + '-asc',  label: f.sort.asc } );
		opts.push( { value: key + '-desc', label: f.sort.desc } );
	}
	return opts;
}

// ---------------------------------------------------------------------------
// Component
// ---------------------------------------------------------------------------

module.exports = exports = defineComponent( {
	name: 'AbMain',
	components: { CdxTextInput, CdxSelect, CdxButton, CdxRadio, AbFilterGroup, AbRangeFilter, AbResultRow, AbResultCard },

	props: {
		// Passed from the entry point, read from data-config attribute on the mount element.
		configName: { type: String, default: 'coasters' },
		// Read from the page by the entry point; null on a page parsed before
		// Template:AttractionBrowser rendered it, and fetched instead.
		initialConfig: { type: Object, default: null },
	},

	setup( props ) {

		// ── Config loading ────────────────────────────────────────────────────
		// Config is fetched from Lua on mount. Everything else waits until it resolves.

		const config        = ref( null );
		const configLoading = ref( true );
		const configError   = ref( null );

		// Reactive filter state — populated after config loads
		const filters     = reactive( {} );
		const sortOptions = ref( [] );

		const currentPage = ref( 1 );
		const filtersOpen = ref( false );

		// Phone filter panel. It is a popover attached to its button, so it is
		// dismissed the three ways a popover always is: the button again, a tap
		// outside, or Escape. There is no close control inside it.
		const filterToggleEl = ref( null );
		const filterPanelEl  = ref( null );

		// attraction-browser.js mounts one instance per .attractionBrowser
		// element, so the panel id has to be per-instance or two browsers on one
		// page would give aria-controls two targets.
		const panelId = 'ab-filter-panel-' + props.configName;

		// pointerdown rather than click, in the capture phase: the panel should
		// be gone by the time the tap lands on whatever is underneath, and a
		// drag that starts inside and ends outside is not a dismissal.
		function onDocumentPointerDown( e ) {
			if ( !filtersOpen.value ) return;
			const panel = filterPanelEl.value;
			const btn   = filterToggleEl.value;
			// The button toggles itself; let its own handler do the work, or the
			// two would fight and the panel would never open.
			if ( btn && btn.contains( e.target ) ) return;
			if ( panel && panel.contains( e.target ) ) return;
			filtersOpen.value = false;
		}

		function onDocumentKeydown( e ) {
			if ( e.key !== 'Escape' || !filtersOpen.value ) return;
			filtersOpen.value = false;
			// Escape is a keyboard dismissal, so focus goes back to the control
			// that opened the panel. A tap outside deliberately does not steal
			// focus like that.
			if ( filterToggleEl.value ) filterToggleEl.value.focus();
		}

		// Desktop sidebar hidden by the reader. Remembered per browser: it is a
		// reading preference, not state anyone else needs, and storage that
		// throws (private mode, blocked site data) just leaves it open.
		const COLLAPSED_KEY    = 'ab-filters-collapsed';
		const filterShowEl     = ref( null );
		const filtersCollapsed = ref( ( () => {
			try { return localStorage.getItem( COLLAPSED_KEY ) === '1'; } catch ( e ) { return false; }
		} )() );

		// Focus follows the panel: onto the button that brings it back when it
		// hides, into the panel when it returns. preventScroll, because the
		// panel is taller than the screen and focusing it scrolled the page.
		function setFiltersCollapsed( collapsed ) {
			filtersCollapsed.value = collapsed;
			try {
				if ( collapsed ) localStorage.setItem( COLLAPSED_KEY, '1' );
				else localStorage.removeItem( COLLAPSED_KEY );
			} catch ( e ) {}
			nextTick( () => {
				const el = collapsed ? filterShowEl.value : filterPanelEl.value;
				if ( el ) el.focus( { preventScroll: true } );
			} );
		}

		// Opening moves focus into the panel so a keyboard or screen-reader user
		// lands on the filters rather than continuing through the results.
		watch( filtersOpen, ( open ) => {
			if ( !open ) return;
			nextTick( () => {
				if ( filterPanelEl.value ) filterPanelEl.value.focus();
			} );
		} );

		// ── Loading / error state ────────────────────────────────────────────

		const optionsLoading = ref( true );
		// Once any options have arrived. A reload keeps the range filters it has
		// (DR-007 §4.4); unmounting them on every filter change made the
		// histograms vanish and threw away each filter's open state.
		const optionsReady   = ref( false );
		const resultsLoading = ref( true );
		// Once any results have arrived. Before that the count says it is loading
		// rather than "0", and the list holds placeholder rows.
		const resultsReady   = ref( false );
		const error          = ref( null );

		// ── Filter options ────────────────────────────────────────────────────

		const countryOptions       = ref( [] );
		const stateOptions         = ref( [] );
		const statusOptions        = ref( [] );
		const listOptions          = ref( {} );
		const historyModeCountsData = ref( {} );
		const locationCounts = ref( null );
		const searchScopeCounts = ref( null );
		const travellingCount   = ref( null );
		const movedCounts       = ref( null );
		const photoCounts       = ref( null );
		const bounds         = ref( {} );
		const histograms     = ref( {} );

		// filters.status is a Set, and ab-filter-group speaks arrays. The
		// fallback matters on the first run: filters is reactive({}) until the
		// config resolves, so filters.status is undefined then.
		const statusSelection = computed( () => [ ...( filters.status || [] ) ] );

		// ── Unit preference ──────────────────────────────────────────────────

		const unitPref = ref( getUnitPref() );

		// ── Results ──────────────────────────────────────────────────────────

		const results     = ref( [] );
		const resultTotal = ref( 0 );
		const grandTotal  = ref( null );

		// ── Pagination ───────────────────────────────────────────────────────

		const pageCount       = computed( () => Math.ceil( resultTotal.value / PAGE_SIZE ) );
		const paginationStart = computed( () => ( currentPage.value - 1 ) * PAGE_SIZE + 1 );
		const paginationEnd   = computed( () => Math.min( currentPage.value * PAGE_SIZE, resultTotal.value ) );

		const pageButtons = computed( () => {
			const total = pageCount.value;
			const cur   = currentPage.value;
			if ( total <= 7 ) return Array.from( { length: total }, ( _, i ) => i + 1 );
			if ( cur <= 4 )         return [ 1, 2, 3, 4, 5, '…', total ];
			if ( cur >= total - 3 ) return [ 1, '…', total - 4, total - 3, total - 2, total - 1, total ];
			return [ 1, '…', cur - 1, cur, cur + 1, '…', total ];
		} );

		// ── Display bound helpers ────────────────────────────────────────────

		// Bounds are always metric — the range filter component handles display conversion
		function rawMin( f ) {
			return ( bounds.value[ f.column.toLowerCase() ] || {} ).min || 0;
		}

		function rawMax( f ) {
			return ( bounds.value[ f.column.toLowerCase() ] || {} ).max || 0;
		}

		// { start, width, counts[] } in metric, or undefined where the column has
		// no span to divide (every row the same value, or only one row).
		function rangeHistogram( f ) {
			return histograms.value[ f.column.toLowerCase() ] || null;
		}

		function rangeHasData( f ) {
			const b = bounds.value[ f.column.toLowerCase() ];
			return b && b.max != null && b.max !== 0;
		}

		// ── Active filter helpers ─────────────────────────────────────────────

		// Search filter config — reads from type='search' entry in filters array
		const searchConfig = computed( () => {
			if ( !config.value ) return null;
			return ( config.value.filters || [] ).find( f => f.type === 'search' ) || null;
		} );

		// The three-way scope of the free-text search. The search reaches past
		// names and past locations as well as current ones, so a hit can be a ride
		// that left the park being searched for twenty years ago -- and until
		// there was a control for it, no way to say so.
		//
		// Offered only while the answer changes something: with nothing former in
		// the results all three options return the same list, and a control that
		// does nothing is worse than no control. It stays put once a non-default
		// scope is chosen, or picking 'Current' would remove the way back.
		const searchScopeOptions = computed( () => {
			const counts = searchScopeCounts.value;
			if ( !filters.nameSearch || !counts ) return [];
			if ( !counts.formerly && filters.searchScope === 'both' ) return [];
			return [
				{ value: 'both',     label: 'Both',     count: counts.both },
				{ value: 'current',  label: 'Current',  count: counts.current },
				{ value: 'formerly', label: 'Formerly', count: counts.formerly },
			];
		} );

		function setSearchScope( value ) {
			filters.searchScope = value;
			currentPage.value   = 1;
		}

		const activeRangeKeys = computed( () => {
			if ( !config.value ) return [];
			const keys = new Set();
			// Include range filters with active min/max values
			for ( const f of ( config.value.filters || [] ) ) {
				if ( f.type !== 'range' ) continue;
				const key   = f.column.toLowerCase();
				const range = filters.rangeFilters[ key ];
				if ( range && ( range.min !== null || range.max !== null ) ) {
					keys.add( key );
				}
			}
			// Also include the current sort field so contextual stats show when sorting by that field
			const [ sortField ] = filters.sort.split( '-' );
			if ( sortField && sortField !== 'name' && sortField !== 'opened' ) {
				keys.add( sortField );
			}
			return [ ...keys ];
		} );

		// The stat columns every row draws, in config order: the default stats,
		// a contextual one while its filter or sort is on (activeRangeKeys), and
		// any an enricher adds (the parks' counts). Decided once for the list,
		// not per row, so the columns line up.
		const statColumns = computed( () => {
			if ( !config.value ) return [];
			const active = activeRangeKeys.value;
			const cols = [];
			for ( const f of ( config.value.filters || [] ) ) {
				if ( f.type !== 'range' || !f.stat ) continue;
				const key = f.column.toLowerCase();
				if ( f.stat === 'contextual' && !active.includes( key ) ) continue;
				cols.push( { key, label: f.columnLabel || f.label, sortable: !!f.sort, hideUnit: false } );
			}
			for ( const e of ( config.value.enrichedStats || [] ) ) {
				cols.push( { key: e.key, label: e.label, sortable: false, hideUnit: !!e.hideUnit } );
			}
			return cols;
		} );

		const yearSortable = computed( () => !!( config.value && ( config.value.filters || [] ).some(
			f => f.type === 'range' && f.column === ( config.value.openedField || 'Opened' ) && f.sort ) ) );

		// 'track_length-desc' -> 'track_length'. Relevance marks no heading.
		const sortField = computed( () => ( filters.sort || '' ).replace( /-(asc|desc)$/, '' ) );
		const sortDir   = computed( () => ( /-desc$/.test( filters.sort || '' ) ? 'desc' : 'asc' ) );
		const sortArrow = computed( () => ( sortDir.value === 'desc' ? '↓' : '↑' ) );

		// First click takes the direction a reader usually wants from that
		// column: A-Z, the biggest number, the oldest year. A second click on
		// the same heading reverses it.
		function sortByColumn( key, firstDir ) {
			const dir = sortField.value === key
				? ( sortDir.value === 'asc' ? 'desc' : 'asc' )
				: firstDir;
			filters.sort = key + '-' + dir;
		}

		// What the click will do, from the menu's own wording where there is one
		// ("Height (tallest first)"), so the heading and the menu agree.
		function sortButtonLabel( label, key ) {
			const next = sortField.value === key
				? ( sortDir.value === 'asc' ? 'desc' : 'asc' )
				: ( key === 'name' || key === 'opened' ? 'asc' : 'desc' );
			const opt = sortOptions.value.find( o => o.value === key + '-' + next );
			const now = sortField.value === key
				? sortOptions.value.find( o => o.value === filters.sort ) : null;
			return ( now ? 'Sorted: ' + now.label + '. ' : '' ) + 'Sort by ' + ( opt ? opt.label : label );
		}

		const hasActiveFilters = computed( () => {
			if ( !config.value ) return false;
			if ( filters.status.size > 0 ) return true;
			if ( filters.countries.length > 0 ) return true;
			if ( filters.states.length > 0 ) return true;
			if ( filters.nameSearch !== '' ) return true;
			if ( filters.locationFilter !== 'both' ) return true;
			if ( filters.travelling ) return true;
			if ( filters.moved ) return true;
			if ( filters.photo ) return true;
			for ( const values of Object.values( filters.listFilters || {} ) ) {
				if ( values.length > 0 ) return true;
			}
			for ( const range of Object.values( filters.rangeFilters || {} ) ) {
				if ( range.min !== null || range.max !== null ) return true;
			}
			return false;
		} );

		// ── Active chips ──────────────────────────────────────────────────────

		const activeChips = computed( () => {
			if ( !config.value ) return [];
			const chips = [];
			const push  = ( key, label, remove ) => chips.push( { key, label, remove } );

			filters.status.forEach( v => {
				const opt   = ( statusOptions.value || [] ).find( s => s.value === v );
				const label = opt ? opt.label : v;
				push( 'status:' + v, 'Status: ' + label, () => { filters.status.delete( v ); } );
			} );

			filters.countries.forEach( v => push( 'country:' + v, 'Country: ' + v, () => {
				filters.countries = filters.countries.filter( c => c !== v );
			} ) );

			if ( filters.countries.length > 0 && filters.locationFilter !== 'both' ) {
				const locLabel = filters.locationFilter === 'formerly' ? 'Formerly located' : 'Currently located';
				push( 'loc', locLabel, () => { filters.locationFilter = 'both'; } );
			}

			if ( filters.nameSearch && filters.searchScope !== 'both' ) {
				const scopeLabel = filters.searchScope === 'formerly'
					? 'Match: former name or location'
					: 'Match: current name and location';
				push( 'qmatch', scopeLabel, () => { filters.searchScope = 'both'; } );
			}

			filters.states.forEach( v => push( 'state:' + v, 'State: ' + v, () => {
				filters.states = filters.states.filter( s => s !== v );
			} ) );

			if ( filters.travelling ) {
				push( 'travelling', 'Travelling', () => { filters.travelling = false; } );
			}

			if ( filters.moved ) {
				push( 'moved', filters.moved === 'yes' ? 'Has moved' : 'Never moved',
					() => { filters.moved = ''; } );
			}

			if ( filters.photo ) {
				push( 'photo', filters.photo === 'yes' ? 'With a photo' : 'Without a photo',
					() => { filters.photo = ''; } );
			}

			for ( const f of listFiltersOf( config.value ) ) {
				const key    = listKey( f );
				const values = filters.listFilters[ key ] || [];
				const opts   = listOptions.value[ key ] || [];
				values.forEach( v => {
					const opt    = opts.find( o => o.value === v );
					// "Product: Family Coaster" alone could be any of six makers'.
					const label  = opt ? opt.label + ( opt.hint ? ' · ' + opt.hint : '' ) : v;
					const hmode  = f.historyType ? ( filters.historyModes[ key ] || 'both' ) : null;
					const suffix = hmode === 'current' ? ' (current)' : hmode === 'formerly' ? ' (former)' : '';
					push( key + ':' + v, f.label + ': ' + label + suffix, () => {
						filters.listFilters[ key ] = filters.listFilters[ key ].filter( x => x !== v );
						if ( filters.listFilters[ key ].length === 0 ) {
							delete filters.historyModes[ key ];
						}
					} );
				} );
			}

			for ( const f of ( config.value.filters || [] ) ) {
				if ( f.type !== 'range' ) continue;
				const key   = f.column.toLowerCase();
				const range = filters.rangeFilters[ key ];
				if ( !range || ( range.min === null && range.max === null ) ) continue;
				const b    = bounds.value[ key ] || {};
				// Determine display unit — imperial when pref is imperial and unitSuffix has both forms
				const isConvertable = f.unitSuffix && typeof f.unitSuffix === 'object';
				const unit = isConvertable && unitPref.value === 'imperial'
					? ' ' + f.unitSuffix.imperial
					: ( f.unitSuffix ? ' ' + ( typeof f.unitSuffix === 'string' ? f.unitSuffix : f.unitSuffix.metric ) : '' );
				// Convert stored metric values to display values for the chip label
				function metricToDisplay( v ) {
					if ( !isConvertable || unitPref.value !== 'imperial' || v == null ) return v;
					const factors = { m: 3.28084, km: 0.621371, 'km/h': 0.621371, cm: 0.393701, kg: 2.20462 };
					return Math.round( v * ( factors[ f.unitSuffix.metric ] || 1 ) );
				}
				push(
					'range:' + key,
					f.label + ': ' + metricToDisplay( range.min !== null ? range.min : b.min ) +
						'–' + metricToDisplay( range.max !== null ? range.max : b.max ) + unit,
					() => { filters.rangeFilters[ key ] = { min: null, max: null }; }
				);
			}

			return chips;
		} );

		// What both badges count. The chips are the authoritative list of what is
		// applied, so counting them is the one definition that cannot drift from
		// what the reader can see. nameSearch sits outside both on purpose: the
		// search box shows its own text, and a filter you are already reading is
		// not one that needs counting.
		const activeFilterCount = computed( () => activeChips.value.length );


		// ── API calls ─────────────────────────────────────────────────────────

		function loadOptions( currentFilters ) {
			optionsLoading.value = true;
			return fetchOptions( props.configName, config.value, currentFilters || null )
				.then( data => {
					statusOptions.value  = ( data.statuses || [] ).map( s => ( {
						...s, label: s.label.charAt( 0 ).toUpperCase() + s.label.slice( 1 )
					} ) );
					countryOptions.value       = data.countries         || [];
						historyModeCountsData.value = data.historyModeCounts || {};
					stateOptions.value   = data.states       || [];
					locationCounts.value = data.locationCounts || null;
					searchScopeCounts.value = data.searchScopeCounts || null;
					travellingCount.value   = data.travellingCount != null ? data.travellingCount : null;
					movedCounts.value       = data.movedCounts || null;
					photoCounts.value       = data.photoCounts || null;
					listOptions.value    = data.listOptions  || {};
					if ( data.bounds ) bounds.value = data.bounds;
					histograms.value = data.histograms || {};
					// Unfiltered whichever call it rode in on.
					if ( data.grandTotal ) grandTotal.value = data.grandTotal;
					optionsLoading.value = false;
					optionsReady.value   = true;
				} )
				.catch( err => {
					error.value          = 'Couldn’t load the filters: ' + err.message;
					optionsLoading.value = false;
				} );
		}

		let debounceTimer        = null;
		let optionsDebounceTimer = null;
		// The search text the last load saw: a change in it is typing.
		let lastSearch           = null;
		// Only the newest query may land. An older one answering late would
		// otherwise replace newer results and clear the loading state early.
		let resultsToken         = 0;

		function loadResults( delay = 0, extra = null ) {
			clearTimeout( debounceTimer );
			debounceTimer = setTimeout( () => {
				resultsLoading.value = true;
				const token = ++resultsToken;
				const [ sortField, sortDir ] = filters.sort.split( '-' );
				fetchResults(
					props.configName, config.value, filters,
					sortField, sortDir, PAGE_SIZE, ( currentPage.value - 1 ) * PAGE_SIZE, extra
				)
					.then( data => {
						if ( token !== resultsToken ) return;
						// The reload a published photo was waiting on has landed:
						// the card shows the photo now, or its gap again if Cargo
						// had not caught up.
						pendingUploads.clear();
						results.value        = data.results || [];
						resultTotal.value    = data.total   || 0;
						if ( data.grandTotal ) grandTotal.value = data.grandTotal;
						resultsLoading.value = false;
						resultsReady.value   = true;
					} )
					.catch( err => {
						if ( token !== resultsToken ) return;
						const msg = err && typeof err === 'object' && err.message ? err.message : String( err || 'Unknown error' );
						error.value = ( msg === 'http' || msg === 'timeout' )
							? 'Couldn’t reach the wiki. Check your connection and try again.'
							: 'Couldn’t load the results: ' + msg;
						resultsLoading.value = false;
					} );
			}, delay );
		}

		// ── Actions ───────────────────────────────────────────────────────────

		function retryLoad() {
			error.value = null;
			Promise.all( [ loadOptions( hasActiveFilters.value ? filters : null ), loadResults() ] );
		}

		function setStatusSelection( values ) {
			filters.status    = new Set( values );
			currentPage.value = 1;
		}

		function removeChip( chip ) {
			chip.remove();
		}

		// ── Product block ─────────────────────────────────────────────────────

		// A status or product block has no columns of its own, so it keys on its
		// type -- there is at most one of each per config, as with country.
		function filterKey( f ) {
			if ( f.type === 'status' )  return '__status__';
			if ( f.type === 'country' ) return '__country__';
			if ( f.type === 'product' ) return '__product__';
			if ( f.type === 'travelling' ) return '__travelling__';
			if ( f.type === 'moved' ) return '__moved__';
			if ( f.type === 'photo' ) return '__photo__';
			return f.argKey || ( f.columns ? f.columns[ 0 ] : f.column );
		}

		// Both options drawn from the start, their counts joining when the
		// options arrive, so the group never changes height.
		function movedOptions() {
			const c = movedCounts.value || {};
			return [
				{ value: 'yes', label: 'Has moved', count: c.yes != null ? c.yes : null },
				{ value: 'no', label: 'Never moved', count: c.no != null ? c.no : null }
			];
		}

		function photoOptions() {
			const c = photoCounts.value || {};
			return [
				{ value: 'yes', label: 'With a photo', count: c.yes != null ? c.yes : null },
				{ value: 'no', label: 'Without a photo', count: c.no != null ? c.no : null }
			];
		}

		// ── View ──────────────────────────────────────────────────────────────

		const viewOptions = [
			{ value: 'list', label: 'List' },
			{ value: 'photos', label: 'Photos' },
		];
		const view = ref( new URLSearchParams( window.location.search ).get( 'view' ) === 'photos' ? 'photos' : 'list' );

		// Same results, drawn the other way: nothing to fetch. The URL follows
		// so a shared link opens in the same view, replaced rather than pushed
		// because Back should undo a filter, not a change of view.
		watch( view, ( now ) => {
			if ( !config.value ) return;
			const params = buildUrlParams( filters, now );
			history.replaceState( {}, '', window.location.pathname + ( params.toString() ? '?' + params.toString() : '' ) );
			( window._paq = window._paq || [] ).push( [ 'trackEvent', 'Attractions browser', 'View', now ] );
		} );

		// ── Adding a photo ────────────────────────────────────────────────────

		// Signed in with the upload right. ImageWizard loads for exactly those
		// readers, so the dialog is there for anyone this lets through. Everyone
		// else gets the plain link to the wizard page, which can say why.
		const canUpload = ref( false );
		if ( mw.config.get( 'wgUserName' ) ) {
			mw.user.getRights().then( rights => {
				canUpload.value = rights.indexOf( 'upload' ) !== -1;
			} );
		}

		// Cards whose photo was published and are waiting on the reload.
		const pendingUploads = reactive( new Set() );

		// How many gaps the current filters hold, for someone who can fill them.
		// The counts are measured without the Photo choice, so with none made
		// they add up to these results.
		const gapNote = computed( () => {
			const c = photoCounts.value;
			if ( view.value !== 'photos' || !canUpload.value || filters.photo || !c || !c.no ) return null;
			return { missing: c.no, total: c.yes + c.no };
		} );

		function addPhoto( item, files ) {
			const upload = item.upload;
			mw.loader.using( 'ext.gadget.ImageWizard' ).then( () => {
				if ( !mw.libs.imageWizard ) throw new Error( 'no wizard' );
				mw.libs.imageWizard.open( {
					files:     files,
					subject:   upload.subject,
					locations: null,
					page:      upload.page,
					label:     upload.label,
					// The article is purged by now. Redraw this page of results
					// rather than reload the browser, which would lose the
					// reader's filters.
					onDone: () => {
						pendingUploads.add( item.pageTitle );
						loadResults();
						loadOptions( filters );
					}
				} );
			} ).catch( () => {
				// Without the dialog the picked files cannot travel; the wizard
				// page asks for them again.
				window.location.href = mw.util.getUrl( 'Coasterpedia:Image Wizard' );
			} );
		}

		// Drawn before the options arrive, with the count joining when they do:
		// one line either way, so nothing moves.
		function travellingOptions( f ) {
			return [ {
				value: 'travelling',
				label: f.optionLabel || 'Travelling only',
				count: travellingCount.value
			} ];
		}

		// The variant level is hidden, not empty, until it has something to say:
		// the module returns no options for it unless exactly one product is
		// selected, because variant names only mean anything under their product.
		function showProductLevel( sub ) {
			if ( !sub.scopedToProduct ) return true;
			return ( listOptions.value[ sub.argKey ] || [] ).length > 0;
		}

		// Changing the product invalidates any variant chosen under the previous
		// one -- "45" belongs to a TORNADO, not to whatever was picked next --
		// so the level below is cleared rather than left to match nothing.
		function setProductLevel( sub, val ) {
			filters.listFilters[ sub.argKey ] = val;
			if ( sub.productValues ) {
				for ( const f of listFiltersOf( config.value || {} ) ) {
					if ( f.scopedToProduct ) filters.listFilters[ listKey( f ) ] = [];
				}
			}
			currentPage.value = 1;
		}

		function clearAll() {
			filters.status         = new Set();
			filters.countries      = [];
			filters.states         = [];
			filters.nameSearch     = '';
			filters.historyModes   = {};
			filters.locationFilter = 'both';
			filters.searchScope    = 'both';
			filters.travelling     = false;
			filters.moved          = '';
			filters.photo          = '';
			for ( const key of Object.keys( filters.listFilters ) ) {
				filters.listFilters[ key ] = [];
			}
			for ( const key of Object.keys( filters.rangeFilters ) ) {
				filters.rangeFilters[ key ] = { min: null, max: null };
			}
			currentPage.value = 1;
		}

		// ── Unit gadget integration ───────────────────────────────────────────

		function refreshUnits() {
			// Fire hook so Gadget-unitselect picks up newly-rendered convertable spans
			mw.hook( 'coasterpedia.units.changed' ).fire( unitPref.value );
		}

		watch( results, () => nextTick( refreshUnits ) );

		// Listen for unit pref changes broadcast by the gadget
		mw.hook( 'coasterpedia.units.changed' ).add( function ( pref ) {
			// The units the page shows, which an on-page switch leaves different
			// from the cookie: only re-read the cookie when nothing was passed.
			const newPref = pref || getUnitPref();
			if ( newPref !== unitPref.value ) {
				unitPref.value = newPref;
			}
		} );

		// Also listen to citizen.preferences.changed directly as a fallback
		mw.hook( 'citizen.preferences.changed' ).add( function ( featureName ) {
			if ( featureName === 'units' ) {
				const newPref = getUnitPref();
				if ( newPref !== unitPref.value ) {
					unitPref.value = newPref;
				}
			}
		} );

		// ── Watchers ──────────────────────────────────────────────────────────

		watch( filters, () => { currentPage.value = 1; } );

		// The search box owns the relevance sort: 'Best match' only means something
		// while there is a query, so it appears with the first character typed and
		// leaves with the last one deleted. Only the DEFAULT sort is swapped in and
		// out — someone who picked Height or Opened keeps it, since ranking by what
		// they typed is not what they asked for.
		watch( () => filters.nameSearch, ( now, before ) => {
			const searching    = ( now    || '' ).trim() !== '';
			const wasSearching = ( before || '' ).trim() !== '';
			if ( searching === wasSearching ) { return; }
			if ( config.value ) {
				sortOptions.value = buildSortOptions( config.value, searching );
			}
			if ( searching && filters.sort === 'name-asc' ) {
				filters.sort = 'relevance-desc';
			} else if ( !searching && filters.sort === 'relevance-desc' ) {
				filters.sort = 'name-asc';
			}
			// The scope qualifies a search, so it leaves with the search. Left
			// standing it would be a filter with no control, no chip and no URL
			// param — silently narrowing the next thing typed into the box.
			if ( !searching ) { filters.searchScope = 'both'; }
		} );

		// Matomo counts each filter once per page load, by its URL key, so a range
		// dragged or a name typed is one use. Filters the page opened with are not
		// the reader's own choice and are seeded as already counted.
		const countedFilters = new Set();
		function filterName( key ) {
			return key === 'q' ? 'search' : key.replace( /_(min|max|history)$/, '' );
		}
		function countFilters( params ) {
			for ( const key of params.keys() ) {
				const name = filterName( key );
				// Typing a search swaps 'Best match' in by itself. The view is not
				// a filter and is counted as its own event.
				if ( name === 'view' || countedFilters.has( name ) || params.get( key ) === 'relevance-desc' ) continue;
				countedFilters.add( name );
				( window._paq = window._paq || [] ).push( [ 'trackEvent', 'Attractions browser', 'Filter', name ] );
			}
		}

		let mountingComplete = false;
		watch( [ filters, currentPage ], () => {
			if ( !config.value || !mountingComplete ) return;
			const params = buildUrlParams( filters, view.value );
			countFilters( params );
			history.pushState( {}, '', window.location.pathname + ( params.toString() ? '?' + params.toString() : '' ) );
			const typing = lastSearch !== null && filters.nameSearch !== lastSearch;
			lastSearch = filters.nameSearch;
			loadResults( typing ? DEBOUNCE_MS : 0 );
			clearTimeout( optionsDebounceTimer );
			optionsDebounceTimer = setTimeout( () => loadOptions( filters ), 600 );
		}, { deep: true } );

		// ── Lifecycle ─────────────────────────────────────────────────────────

		onMounted( () => {
			document.addEventListener( 'pointerdown', onDocumentPointerDown, true );
			document.addEventListener( 'keydown', onDocumentKeydown );

			// Fetch config first, then initialise filter state and kick off data loads.
			( props.initialConfig ? Promise.resolve( props.initialConfig ) : fetchConfig( props.configName ) )
				.then( cfg => {
					config.value = cfg;

					// Initialise filter state now that we have the config shape.
					// Suppress the watcher during this assignment so it doesn't
					// fire a redundant options reload.
					const initial = parseUrlParams( cfg );
					Object.assign( filters, initial );

					// After parsing, not before: whether 'Best match' belongs in the
					// list depends on whether the URL arrived carrying a query.
					sortOptions.value = buildSortOptions(
						cfg, ( initial.nameSearch || '' ).trim() !== '' );

					configLoading.value = false;

					// One options call, filtered if the URL carries filters: its
				// grand total and bounds are unfiltered either way, so the
				// unfiltered call that used to go first bought nothing and cost a
				// second. The first results call carries the grand total too, so
				// the whole "N of M" line lands with the first rows.
				const optionsPromise = loadOptions( hasActiveFilters.value ? filters : null );

				return Promise.all( [ optionsPromise, loadResults( 0, { grand_total: 1 } ) ] );
				} )
				.then( () => {
					lastSearch       = filters.nameSearch;
					for ( const key of buildUrlParams( filters ).keys() ) countedFilters.add( filterName( key ) );
					mountingComplete = true;
				} )
				.catch( err => {
					configError.value   = 'Couldn’t load the browser: ' + err.message;
					configLoading.value = false;
					mountingComplete = true;
				} );

			// Auto-retry when tab becomes visible again after a network failure (common on iOS)
			document.addEventListener( 'visibilitychange', () => {
				if ( document.visibilityState === 'visible' && error.value ) {
					retryLoad();
				}
			} );
		} );

		onUnmounted( () => {
			document.removeEventListener( 'pointerdown', onDocumentPointerDown, true );
			document.removeEventListener( 'keydown', onDocumentKeydown );
		} );

		return {
			config, configLoading, configError,
			filterKey, showProductLevel, setProductLevel, travellingOptions, movedOptions, photoOptions,
			view, viewOptions, canUpload, pendingUploads, gapNote, addPhoto,
			filters, currentPage, filtersOpen, filterToggleEl, filterPanelEl, panelId,
			filtersCollapsed, filterShowEl, setFiltersCollapsed,
			sortOptions,
			optionsLoading, optionsReady, resultsLoading, resultsReady, error,
			countryOptions, stateOptions, statusOptions,
			listOptions, locationCounts,
			bounds,
			results, resultTotal, grandTotal,
			pageCount, paginationStart, paginationEnd, pageButtons,
			searchConfig, activeRangeKeys, statusSelection,
			statColumns, yearSortable, sortField, sortArrow, sortByColumn, sortButtonLabel, hasActiveFilters, activeChips,
			activeFilterCount, retryLoad,
			searchScopeOptions, setSearchScope,
			historyModeCountsData,
			rawMin, rawMax, rangeHasData, rangeHistogram,
			unitPref,
			setStatusSelection, removeChip, clearAll,
		};
	}
} );
</script>
