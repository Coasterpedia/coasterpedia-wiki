<template>
	<div class="iw-companypicker">
		<!-- Resolved selection -->
		<div v-if="company" class="iw-selected">
			<cdx-icon :icon="cdxIconCheck" class="iw-selected__tick"></cdx-icon>
			<span class="iw-selected__name">{{ company.name || company.page }}<span v-if="company.manual" class="iw-selected__new"> (no article yet)</span></span>
			<button type="button" class="iw-linkbtn" @click="clear">Change</button>
		</div>

		<cdx-lookup
			v-else
			v-model:selected="sel"
			:menu-items="menuItems"
			:menu-config="{ visibleItemLimit: 6 }"
			placeholder="Search for the company"
			aria-label="Company"
			@input="onInput"
			@update:selected="onSelect"
		>
			<template #no-results>No articles found.</template>
		</cdx-lookup>
	</div>
</template>

<script>
// Whose logo it is, when that is a company: a park operator, a manufacturer or
// a brand. Backed by api.searchPages, a prefix search of every article, since
// no one Cargo table lists all three. A company with no article yet can still
// be named with the "Use …" item, and its name becomes a red link, as a new
// park does. Shown as a resolved line once chosen, like the park picker.
// Emits `change` with { page, name, manual? } or null.
const { defineComponent, ref } = require( 'vue' );
const { CdxLookup, CdxIcon } = require( '@wikimedia/codex' );
const { cdxIconCheck } = require( './icons.json' );
const api = require( './image-wizard-api.js' );

// Marks the "use what you typed" item, so it cannot collide with a real title.
const CUSTOM = '\u0000iwcustom:';

module.exports = exports = defineComponent( {
	name: 'ImageWizardCompanyPicker',
	components: { CdxLookup, CdxIcon },

	props: {
		company: { type: Object, default: null }
	},

	emits: [ 'change' ],

	setup( props, { emit } ) {
		const sel       = ref( null );
		const menuItems = ref( [] );

		// Debounced like the category picker, and an answer a later keystroke has
		// overtaken is dropped.
		let timer = null, seq = 0;
		function onInput( value ) {
			const q = String( value || '' ).trim();
			if ( timer ) { clearTimeout( timer ); }
			if ( !q ) { menuItems.value = []; return; }
			const mine = ++seq;
			timer = setTimeout( function () {
				api.searchPages( q ).then( function ( results ) {
					if ( mine !== seq ) { return; }
					const items = results.map( function ( r ) { return { value: r.page, label: r.page }; } );
					const low = q.toLowerCase();
					if ( !results.some( function ( r ) { return r.page.toLowerCase() === low; } ) ) {
						items.push( { value: CUSTOM + q, label: 'Use “' + q + '”', description: 'No article yet' } );
					}
					menuItems.value = items;
				} ).catch( function () { if ( mine === seq ) { menuItems.value = []; } } );
			}, 200 );
		}
		function onSelect( value ) {
			if ( !value ) { return; }
			sel.value = null;
			if ( value.indexOf( CUSTOM ) === 0 ) {
				const name = value.slice( CUSTOM.length );
				emit( 'change', { page: name, name: name, manual: true } );
				return;
			}
			emit( 'change', { page: value, name: value } );
		}
		function clear() { emit( 'change', null ); }

		return { sel, menuItems, cdxIconCheck, onInput, onSelect, clear };
	}
} );
</script>
