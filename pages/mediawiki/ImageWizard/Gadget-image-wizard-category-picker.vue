<template>
	<div class="iw-catpicker">
		<cdx-multiselect-lookup
			v-model:input-chips="chips"
			v-model:selected="selected"
			:menu-items="menuItems"
			:menu-config="menuConfig"
			aria-label="Categories"
			placeholder="Search categories…"
			@input="onInput"
		>
			<template #no-results>No categories found.</template>
		</cdx-multiselect-lookup>

		<!-- Named, not just counted: "3 will be created" tells you a mistake
		     happened but not which chip it was, and a typo'd category is the
		     whole failure mode this is here to catch. -->
		<cdx-message v-if="newNames.length" type="notice" inline class="iw-catpicker__new">
			{{ newNames.length === 1 ? 'This category doesn’t exist yet' : 'These categories don’t exist yet' }}
			and will show as a red link: {{ newNames.join( ', ' ) }}.
		</cdx-message>
	</div>
</template>

<script>
// Manual category picker. Backed by api.searchCategories (a prefix search over
// the Category namespace, the reusable half of UploadWizard's category widget),
// it lets the contributor search existing categories AND commit a
// not-yet-existing one via a synthetic "Add …" item, since Coasterpedia's
// category tree isn't exhaustive. Selecting several is allowed. Emits `change`
// with an array of bare category names (no "Category:" prefix), which the
// subject stores verbatim.
//
// Used in three places, all sharing one store (subject.categories): the
// cascade's "Other" type, where a category is the only signal there is; the
// Details stage, for extras on any photo; and the file-page editor, where the
// list seeded in is every category the page already has.
//
// A chip whose category has no page is flagged — with a warning icon on the
// chip and by name underneath. Committing a new category is a normal, allowed
// thing to do here (which is why this is a notice and never blocks), but a
// TYPO is indistinguishable from a deliberate new category until someone says
// out loud which ones are new. That signal is carried over from the Blazor
// tagger, where the same chips were drawn red.
//
// Controlled-ish: props.categories is the source of truth the parent persists;
// local chips/selected mirror it. A guarded watch reseeds only on a genuine
// outside change (e.g. switching to a different photo), never on the echo of our
// own emit, so there's no update loop.
const { defineComponent, ref, computed, watch } = require( 'vue' );
const { CdxMultiselectLookup, CdxMessage } = require( '@wikimedia/codex' );
const { cdxIconAlert } = require( './icons.json' );
const api = require( './image-wizard-api.js' );

function toChips( names ) {
	return ( names || [] ).map( function ( n ) { return { value: n, label: n }; } );
}
function sameNames( a, b ) {
	return JSON.stringify( a || [] ) === JSON.stringify( b || [] );
}
function namesOf( chipList ) {
	return ( chipList || [] ).map( function ( c ) { return String( c.value ); } );
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardCategoryPicker',
	components: { CdxMultiselectLookup, CdxMessage },

	props: {
		categories: { type: Array, default: function () { return []; } }
	},

	emits: [ 'change' ],

	setup( props, { emit } ) {
		const chips     = ref( toChips( props.categories ) );
		const selected  = ref( ( props.categories || [] ).slice() );
		const menuItems = ref( [] );
		// name -> boolean. Absent means "not checked yet", which reads as
		// existing: a category is innocent until the API says otherwise, so a
		// slow or failed check never flashes a false warning.
		const existence = ref( {} );
		// A single stable object — an inline literal would be a fresh prop each
		// render, needlessly churning the child.
		const menuConfig = { visibleItemLimit: 6 };

		const newNames = computed( function () {
			return namesOf( chips.value ).filter( function ( n ) {
				return existence.value[ n ] === false;
			} );
		} );

		// CdxMultiselectLookup owns `chips`/`selected` via their v-models; we must
		// never write them back from their own update events (a fresh array ref
		// each time makes the child reconcile → re-emit → loop, which locks up the
		// tab). Instead: READ chips here and surface the names, but only when they
		// actually differ from what the parent already holds — that suppresses the
		// echo of our own emit (parent stores → props.categories updates → this
		// fires again with an identical set → no re-emit).
		watch( chips, function ( list ) {
			const names = namesOf( list );
			if ( !sameNames( names, props.categories ) ) {
				emit( 'change', names );
			}
			checkExistence( names );
		}, { deep: true } );

		// Reseed from the parent only on a genuine outside change (e.g. switching
		// to a different photo). The content guard means persisting our own emit
		// (an identical set) never triggers a reseed, so there's no update loop.
		watch( () => props.categories, function ( cats ) {
			const cur = namesOf( chips.value );
			if ( !sameNames( cur, cats ) ) {
				chips.value    = toChips( cats );
				selected.value = ( cats || [] ).slice();
			}
		} );

		// Ask about names we haven't asked about before, then paint the answers
		// onto the chips.
		//
		// Painting means writing chips.value — the one thing the loop warning
		// above says not to do casually. It is safe here for two reasons: it only
		// runs when an icon actually changes (so it cannot ping-pong), and the
		// chips watcher it re-triggers compares NAMES, which this never alters,
		// so that pass emits nothing and stops.
		// `checking` serialises the queries — two in flight would race on
		// `existence` and the second's Object.assign could drop the first's answers.
		// But it must only DEFER a name, never discard it: a chip added while a
		// check was running used to be dropped from the queue and never asked about
		// again, so a typo'd category silently kept reading as existing — the exact
		// signal this picker exists to give. Re-run for whatever is still unknown
		// once the in-flight call settles.
		let checking = false;
		function checkExistence( names ) {
			const unknown = ( names || [] ).filter( function ( n ) {
				return existence.value[ n ] === undefined;
			} );
			if ( !unknown.length ) {
				paint();
				return;
			}
			if ( checking ) { return; }
			checking = true;
			api.categoriesExist( unknown ).then( function ( map ) {
				existence.value = Object.assign( {}, existence.value, map );
			} ).catch( function () {} ).then( function () {
				// Every name asked about now has an answer, whether or not one came
				// back. categoriesExist keys its result on the SANITISED name, so a
				// chip carrying a character no page title may hold (typed into the
				// "new category" field) can come back unkeyed — and a failed call
				// answers nothing at all. Either way the name would stay undefined,
				// be re-queued below, and spin the retry into an endless request
				// loop. Defaulting the strays to "exists" is the rule the rest of
				// this file already follows: a category is innocent until the API
				// says otherwise, so an unanswerable name never flashes a warning.
				const settled = Object.assign( {}, existence.value );
				unknown.forEach( function ( n ) {
					if ( settled[ n ] === undefined ) { settled[ n ] = true; }
				} );
				existence.value = settled;
				checking = false;
				paint();
				// Names added WHILE that was in flight were skipped by the guard above
				// rather than dropped — ask about them now. This terminates because
				// every name asked about above now has an answer, so each pass can
				// only ever cover chips that arrived since.
				const pending = namesOf( chips.value ).filter( function ( n ) {
					return existence.value[ n ] === undefined;
				} );
				if ( pending.length ) { checkExistence( pending ); }
			} );
		}
		function paint() {
			let changed = false;
			const next = chips.value.map( function ( c ) {
				const missing = existence.value[ String( c.value ) ] === false;
				const has = !!c.icon;
				if ( missing === has ) { return c; }
				changed = true;
				const copy = Object.assign( {}, c );
				if ( missing ) { copy.icon = cdxIconAlert; } else { delete copy.icon; }
				return copy;
			} );
			if ( changed ) { chips.value = next; }
		}
		checkExistence( namesOf( chips.value ) );

		// Debounced category search. A network round-trip per keystroke is wasteful;
		// coalesce to the last input after a short pause (mirrors UploadWizard's
		// debounce on its own category field).
		let timer = null, seq = 0;
		function onInput( value ) {
			const q = String( value || '' ).trim();
			if ( timer ) { clearTimeout( timer ); }
			if ( !q ) { menuItems.value = []; return; }
			const mine = ++seq;
			timer = setTimeout( function () {
				api.searchCategories( q ).then( function ( results ) {
					// A later keystroke already superseded this response — drop it.
					if ( mine !== seq ) { return; }
					const items = results.map( function ( r ) {
						return {
							value: r.title,
							label: r.title,
							description: ( r.count || r.count === 0 ) ?
								r.count + ' member' + ( r.count === 1 ? '' : 's' ) : undefined
						};
					} );
					// Offer the typed value when it isn't an exact match, so a new
					// category can be committed (value/label stay the clean name; the
					// "new" hint lives in the description).
					const low = q.toLowerCase();
					if ( !results.some( function ( r ) { return r.title.toLowerCase() === low; } ) ) {
						items.push( { value: q, label: q, description: 'New category' } );
					}
					menuItems.value = items;
				} ).catch( function () { if ( mine === seq ) { menuItems.value = []; } } );
			}, 200 );
		}

		return { chips, selected, menuItems, menuConfig, newNames, onInput };
	}
} );
</script>
