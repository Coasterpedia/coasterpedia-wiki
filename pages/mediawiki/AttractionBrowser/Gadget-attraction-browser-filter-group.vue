<template>
	<div class="ab-filter-group" :class="{ 'ab-filter-group--collapsed': collapsed }">
		<!-- Clear is a sibling of the toggle, not inside it: a control inside a
		     button can't be reached by keyboard, and its word would be read as
		     part of the toggle's name. The chevron toggles on click too, so the
		     whole row still opens the group. -->
		<div class="ab-filter-group__headrow">
			<button
				type="button"
				ref="headEl"
				class="ab-filter-group__head"
				:aria-expanded="collapsed ? 'false' : 'true'"
				@click="collapsed = !collapsed">
				<span class="ab-filter-group__label">{{ label }}</span>
				<!-- Collapsed, the ticks are out of sight, so the head says what is
				     chosen. Open, the options below say it better than a summary
				     could, and repeating it there would be the same state twice. -->
				<span v-if="collapsed && selectedSummary" class="ab-filter-group__summary">· {{ selectedSummary }}</span>
			</button>
			<button
				v-if="modelValue.length > 0"
				type="button"
				class="ab-filter-group__clear"
				:aria-label="'Clear ' + label + ' filter'"
				@click="clear"
			>Clear</button>
			<span class="ab-filter-group__chevron" aria-hidden="true" @click="collapsed = !collapsed">›</span>
		</div>

		<!-- Grows open and shrinks shut (attraction-browser-collapse.js). -->
		<transition :css="false" @enter="collapseEnter" @leave="collapseLeave">
		<div v-if="!collapsed" class="ab-filter-group__body">
			<!-- Only when there is something the list is not already showing.
			     A box that searches five visible options is a control asking to
			     be operated for nothing; Class offered one over three. It stays
			     put once typing starts, even if the query narrows the list back
			     under the limit, or it would vanish under the cursor. -->
			<div v-if="showSearch" class="ab-filter-group__search">
				<cdx-search-input
					v-model="searchQuery"
					:placeholder="'Search ' + label.toLowerCase() + '…'"
					:aria-label="'Search ' + label.toLowerCase()"></cdx-search-input>
			</div>

			<!-- Order: the module sends options most common first, which is
			     what the top ten are for. A reader looking for a name they
			     already know scans alphabetically instead, and a top ten of
			     names starting with A answers nothing, so A–Z lists every
			     option. Offered on the same lists as the search box: a short
			     list is read at a glance in either order. -->
			<div v-if="showOrder" class="ab-filter-group__order">
				<div class="t-segmented" role="group" :aria-label="'Order ' + label.toLowerCase()">
					<button
						type="button"
						class="t-segmented__option"
						:aria-pressed="order === 'count' ? 'true' : 'false'"
						@click="setOrder( 'count' )">Most common</button>
					<button
						type="button"
						class="t-segmented__option"
						:aria-pressed="order === 'az' ? 'true' : 'false'"
						@click="setOrder( 'az' )">A–Z</button>
				</div>
			</div>

			<!-- Before the first options arrive: lines where they will be. -->
			<div v-if="pending && !options.length" class="ab-filter-group__options" aria-hidden="true">
				<span v-for="n in 4" :key="n" class="ab-pending-line ab-filter-group__pending"></span>
			</div>

			<div class="ab-filter-group__options">
				<div
					v-for="option in visibleOptions"
					:key="option.value"
					class="ab-filter-group__option"
					:class="{ 'ab-filter-group__option--selected': modelValue.includes( option.value ) }"
				>
					<cdx-checkbox
						:model-value="modelValue"
						:input-value="option.value"
						@update:model-value="val => $emit( 'update:modelValue', val )"
					><span class="ab-filter-group__option-label">{{ option.label }}</span><!--
						A product's maker: the same line on every product, not a
						bracket on the few whose names collide.
					--><span v-if="option.hint" class="ab-filter-group__option-hint">{{ option.hint }}</span></cdx-checkbox>
					<span v-if="option.count != null" class="ab-filter-group__option-count">{{ option.count.toLocaleString() }}</span>
				</div>
			</div>

			<button
				v-show="( hasMore || showAll ) && order !== 'az'"
				class="ab-filter-group__more"
				@click="showAll = !showAll"
			>
				{{ showAll ? 'Show less' : '+ ' + hiddenCount + ' more' }}
			</button>

			<!-- History sub-filter: a follow-up question about the values above,
			     so it sits below the answer it depends on rather than in a box
			     drawn around it. Only appears once something is selected. -->
			<div v-if="hasHistory" class="ab-filter-group__history-select">
				<cdx-select
					:selected="historyMode"
					:menu-items="historyMenuItems"
					@update:selected="val => $emit( 'update:historyMode', val )"
				></cdx-select>
			</div>
		</div>
		</transition>
	</div>
</template>

<script>
const { defineComponent, ref, computed } = require( 'vue' );
const { CdxSearchInput, CdxCheckbox, CdxSelect } = require( '@wikimedia/codex' );
const collapse = require( './attraction-browser-collapse.js' );

// On a phone the filter panel is a popover that opens at whatever height its
// contents want, and fourteen expanded groups is not a panel, it is a page. So
// every group starts collapsed there and the reader opens the one they came for.
// On a desktop only the groups the config marks `collapsed` do, unless they
// arrive set: a year page's ?opened=2025 link is a reader who came to adjust it.
// Guarded because the offline harness evaluates this script block in Node,
// where there is no window.
function startsCollapsed( configured, set ) {
	const phone = typeof window !== 'undefined' &&
		typeof window.matchMedia === 'function' &&
		window.matchMedia( '(max-width: 720px)' ).matches;
	return phone || ( !!configured && !set );
}


// The reader's order for each group, by label, remembered per browser like the
// hidden sidebar: a reading preference nobody else needs. Storage that throws
// (private mode, blocked site data) leaves every group most common first.
const ORDER_KEY = 'ab-filter-order';

function readOrders() {
	try {
		const saved = JSON.parse( localStorage.getItem( ORDER_KEY ) || '{}' );
		return saved && typeof saved === 'object' ? saved : {};
	} catch ( e ) { return {}; }
}

function saveOrder( label, order ) {
	try {
		const saved = readOrders();
		if ( order === 'az' ) saved[ label ] = 'az';
		else delete saved[ label ];
		if ( Object.keys( saved ).length ) localStorage.setItem( ORDER_KEY, JSON.stringify( saved ) );
		else localStorage.removeItem( ORDER_KEY );
	} catch ( e ) {}
}

// Alphabetical by label, then by hint, so two products with one name sit in
// their makers' order. Numeric, so "Boomerang 2" comes before "Boomerang 10".
// The Unknown bucket stays last: it is the absence of a name, and the module
// puts it last in the count order for the same reason.
const collator = typeof Intl !== 'undefined'
	? new Intl.Collator( undefined, { sensitivity: 'base', numeric: true } )
	: { compare: ( a, b ) => ( a < b ? -1 : a > b ? 1 : 0 ) };

function sortAlphabetically( options ) {
	const isUnknown = ( o ) => String( o.value ).toLowerCase() === 'unknown';
	return options.slice().sort( ( a, b ) =>
		( isUnknown( a ) - isUnknown( b ) ) ||
		collator.compare( a.label || '', b.label || '' ) ||
		collator.compare( a.hint || '', b.hint || '' ) );
}

module.exports = exports = defineComponent( {
	name: 'AbFilterGroup',
	components: { CdxSearchInput, CdxCheckbox, CdxSelect },

	props: {
		label:        { type: String,  required: true },
		options:      { type: Array,   default: () => [] },  // [{ value, label, count, hint? }]
		modelValue:   { type: Array,   default: () => [] },  // selected values
		searchable:   { type: Boolean, default: false },
		initialLimit: { type: Number,  default: 10 },
		hasHistory:    { type: Boolean, default: false },     // true when filter has historyType and values selected
		historyMode:   { type: String,  default: 'both' },    // 'both' | 'current' | 'formerly'
		historyCounts: { type: Object,  default: null },      // { both: N, current: N, formerly: N }
		pending:       { type: Boolean, default: false },     // options not loaded yet: draw placeholder lines
		startCollapsed: { type: Boolean, default: false },     // config's `collapsed`: a rarely used group
	},

	emits: [ 'update:modelValue', 'update:historyMode' ],

	setup( props, { emit } ) {
		// Clear removes itself, which would drop focus to <body>; hand it to
		// the group's toggle instead.
		const headEl = ref( null );
		const clear = () => {
			emit( 'update:modelValue', [] );
			if ( headEl.value ) headEl.value.focus();
		};
		const collapsed   = ref( startsCollapsed( props.startCollapsed, props.modelValue.length > 0 ) );
		const searchQuery = ref( '' );
		const showAll     = ref( false );
		const order       = ref( readOrders()[ props.label ] === 'az' ? 'az' : 'count' );

		function setOrder( value ) {
			order.value = value;
			saveOrder( props.label, value );
		}

		const historyMenuItems = computed( () => {
			const fmt = ( n ) => n != null ? ' (' + n.toLocaleString() + ')' : '';
			const c = props.historyCounts;
			return [
				{ value: 'both',     label: 'All'     + ( c ? fmt( c.all )     : '' ) },
				{ value: 'current',  label: 'Current' + ( c ? fmt( c.current ) : '' ) },
				{ value: 'formerly', label: 'Former'  + ( c ? fmt( c.former )  : '' ) },
			];
		} );

		const orderedOptions = computed( () => {
			const opts = props.options || [];
			return order.value === 'az' ? sortAlphabetically( opts ) : opts;
		} );

		const filteredOptions = computed( () => {
			const opts = orderedOptions.value;
			if ( !props.searchable || !searchQuery.value ) return opts;
			const q = searchQuery.value.toLowerCase();
			// The hint too, so typing "Vekoma" finds Vekoma's products.
			return opts.filter( o => o.label.toLowerCase().includes( q ) ||
				( o.hint || '' ).toLowerCase().includes( q ) );
		} );

		const visibleOptions = computed( () => {
			if ( showAll.value || searchQuery.value || order.value === 'az' ) {
				return filteredOptions.value;
			}
			// Always show selected options even if beyond the initial limit
			const selected   = filteredOptions.value.filter( o => props.modelValue.includes( o.value ) );
			const unselected = filteredOptions.value
				.filter( o => !props.modelValue.includes( o.value ) )
				.slice( 0, Math.max( 0, props.initialLimit - selected.length ) );
			return [ ...selected, ...unselected ];
		} );

		const hasMore = computed( () =>
			!showAll.value && !searchQuery.value && order.value !== 'az' &&
			filteredOptions.value.length > props.initialLimit
		);

		// Longer than the top ten, whatever the order: the test the search box
		// makes, asked of the whole list so the control does not vanish when
		// A–Z or a query has already brought everything into view.
		const showOrder = computed( () =>
			( props.options || [] ).length > props.initialLimit
		);

		const showSearch = computed( () =>
			props.searchable &&
			( hasMore.value || showAll.value || order.value === 'az' || !!searchQuery.value )
		);

		const hiddenCount = computed( () =>
			filteredOptions.value.length - visibleOptions.value.length
		);

		// Name one selection and count the rest -- 'UK +2'. A truncated list of
		// three long country names says less in more room, and the number is
		// the part that answers "is there more than I can see". The one named
		// is the first in the order the group shows when it is opened, A–Z
		// included, not the order they were ticked in.
		//
		// A ?country=uk URL renders this group before fetchOptions returns, so
		// there is a window with a selection and nothing to name it with. The
		// raw value is lowercased by the URL parser, so printing it would show
		// 'uk'; the count alone is honest for the half-second it lasts.
		const selectedSummary = computed( () => {
			const values = props.modelValue || [];
			if ( !values.length ) return '';
			const first = orderedOptions.value.find( o => values.includes( o.value ) );
			if ( !first ) return values.length + ' selected';
			return values.length > 1 ? first.label + ' +' + ( values.length - 1 ) : first.label;
		} );

		return {
			headEl, clear,
			collapsed, searchQuery, showAll, showSearch, showOrder, order, setOrder, visibleOptions, hasMore, hiddenCount, historyMenuItems, selectedSummary,
			collapseEnter: collapse.enter, collapseLeave: collapse.leave
		};
	}
} );
</script>
