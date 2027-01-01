<template>
	<div class="iw-countrypicker">
		<!-- Resolved selection -->
		<div v-if="country" class="iw-selected">
			<span class="iw-selected__name">{{ country }}</span>
			<button type="button" class="iw-linkbtn" @click="clear">Change</button>
		</div>

		<!-- Searchable list + free-typed custom entry -->
		<cdx-lookup
			v-else
			v-model:selected="sel"
			:menu-items="menuItems"
			:menu-config="{ visibleItemLimit: 6 }"
			:placeholder="placeholder"
			@input="onInput"
			@update:selected="onSelect"
		>
			<template #no-results>No countries found.</template>
		</cdx-lookup>
	</div>
</template>

<script>
// A searchable country picker backed by the canonical list from
// Module:TemplateData/values (via api.getCountries, fetched once). The list is
// filtered client-side; a country NOT in the list can still be committed via a
// synthetic "Use …" item, because the list isn't meant to be exhaustive. Shown
// as a resolved chip once chosen (mirroring the park picker), so CdxLookup never
// has to persist a selection. Emits `change` with the country string or null.
const { defineComponent, ref, onMounted } = require( 'vue' );
const { CdxLookup } = require( '@wikimedia/codex' );
const api = require( './image-wizard-api.js' );

// Sentinel marking the "use what you typed" menu item, so a custom value is
// distinguishable from a real list entry on selection.
const CUSTOM = '\u0000iwcustom:';

module.exports = exports = defineComponent( {
	name: 'ImageWizardCountryPicker',
	components: { CdxLookup },

	props: {
		country:     { type: String, default: null },
		placeholder: { type: String, default: 'Country' }
	},

	emits: [ 'change' ],

	setup( props, { emit } ) {
		const all       = ref( [] );
		const menuItems = ref( [] );
		const sel       = ref( null );

		function rebuild( query ) {
			const s   = ( query || '' ).trim();
			const low = s.toLowerCase();
			const matches = s
				? all.value.filter( ( c ) => c.toLowerCase().indexOf( low ) !== -1 )
				: all.value.slice();
			const items = matches.map( ( c ) => ( { value: c, label: c } ) );
			// Offer the typed value when it isn't an exact list entry.
			if ( s && !all.value.some( ( c ) => c.toLowerCase() === low ) ) {
				items.push( { value: CUSTOM + s, label: 'Use \u201c' + s + '\u201d' } );
			}
			menuItems.value = items;
		}

		onMounted( function () {
			api.getCountries()
				.then( ( list ) => { all.value = list || []; rebuild( '' ); } )
				.catch( () => { all.value = []; } );
		} );

		function onInput( value ) { rebuild( value ); }
		function onSelect( value ) {
			if ( !value ) { return; }
			const c = value.indexOf( CUSTOM ) === 0 ? value.slice( CUSTOM.length ) : value;
			sel.value = null;
			emit( 'change', c );
		}
		function clear() { emit( 'change', null ); }

		return { sel, menuItems, onInput, onSelect, clear };
	}
} );
</script>
