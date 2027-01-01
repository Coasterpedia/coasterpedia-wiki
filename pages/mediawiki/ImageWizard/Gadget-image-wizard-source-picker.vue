<template>
	<div class="iw-srcpick">
		<!-- The branch question. Once answered it collapses to its answer, so
		     everything below sits directly under the thing it depends on rather
		     than under a list of three — no panel needed to say so. -->
		<div v-if="branchOpen" class="iw-optionlist">
			<image-wizard-option
				v-for="b in BRANCHES"
				:key="b.value"
				:label="b.label"
				:description="b.description"
				:selected="sel.branch === b.value"
				@select="chooseBranch( b.value )"
			></image-wizard-option>
		</div>
		<p v-else class="iw-answer">
			<span class="iw-answer__label">Source</span>
			<span class="iw-answer__value">{{ branchLabel }}</span>
			<button type="button" class="iw-linkbtn" @click="branchOpen = true">Change</button>
		</p>

		<!-- mine -->
		<template v-if="sel.branch === 'mine'">
			<licence-picker
				:licence-id="sel.licenceId || 'cc-by-sa-4.0'"
				:custom-licence="sel.customLicence || ''"
				@change="onLicence"
			></licence-picker>

			<!-- Prefilled with the account name rather than left blank: the box
			     shows what is about to be published, so someone who publishes
			     under another name edits an answer instead of supplying one. -->
			<div class="iw-source__field iw-source__field--custom">
				<label class="iw-source__flabel">Credit as</label>
				<cdx-text-input :model-value="sel.credit || ''" :placeholder="currentUser" @update:model-value="( v ) => patch( { credit: v } )"></cdx-text-input>
				<p class="iw-source__hint">Shown on the file page as the author, linked to your user page.</p>
			</div>
		</template>

		<!-- found -->
		<template v-else-if="sel.branch === 'found'">
			<!-- Same collapse one level down. Open until the user actually picks:
			     foundModeOf() defaults to 'known', and stating a default back as
			     though it were an answer would be a lie. -->
			<div v-if="modeOpen" class="iw-optionlist">
				<image-wizard-option
					v-for="m in FOUND_MODES"
					:key="m.value"
					:label="m.label"
					:description="m.description"
					:selected="foundMode === m.value"
					@select="chooseMode( m.value )"
				></image-wizard-option>
			</div>
			<!-- The one question on this stage that is never asked out loud: the
			     two options are about licensing and nothing above them says so.
			     Collapsed it would be a bare sentence with no key, so the key is
			     where the question would have been. -->
			<p v-else class="iw-answer">
				<span class="iw-answer__label">Licence</span>
				<span class="iw-answer__value">{{ modeLabel }}</span>
				<button type="button" class="iw-linkbtn" @click="modeOpen = true">Change</button>
			</p>

			<template v-if="foundMode === 'known'">
				<div v-for="grp in SOURCE_GROUPS" :key="grp.label" class="iw-chipgroup">
					<p class="iw-chipgroup__label">{{ grp.label }}</p>
					<div class="iw-chiprow">
						<button v-for="s in grp.items" :key="s.id" type="button" class="t-facet" :aria-pressed="sel.sourceId === s.id" @click="patch( { sourceId: s.id } )">{{ s.label }}</button>
					</div>
				</div>

				<cdx-message v-if="cfg && cfg.video" type="notice" inline>
					We check each video's licence on {{ cfg.name }}. You can only use images from videos marked Creative Commons there.
				</cdx-message>
				<cdx-message v-else-if="cfg && cfg.lookup" type="notice" inline>
					We read each photo's licence from its {{ cfg.label }} link.
					{{ cfg.smallOnly ?
						cfg.label + ' only sends us small copies, so upload the original you downloaded from there.' :
						'If your copy is smaller than the photo there, we upload the full-size one instead.' }}
				</cdx-message>
				<cdx-message v-else-if="cfg && cfg.tier === 'direct'" type="notice" inline>
					If you paste the {{ cfg.label }} link on the Upload step instead, we fetch the licence and credit for you.
				</cdx-message>
			</template>

			<!-- per-item credit/link/licence (hidden in batch mode: handled per photo) -->
			<template v-if="perItemFields">
				<div v-if="fields.licence" class="iw-source__field">
					<label class="iw-source__flabel">Licence template</label>
					<div class="iw-source__inputrow">
						<cdx-text-input :model-value="sel.foundLicence || ''" :placeholder="egTemplate" @update:model-value="( v ) => patch( { foundLicence: v } )"></cdx-text-input>
						<licence-preview :wikitext="sel.foundLicence || ''"></licence-preview>
					</div>
				</div>
				<div v-if="fields.author" class="iw-source__field">
					<label class="iw-source__flabel">Author / credit</label>
					<cdx-text-input :model-value="sel.author || ''" placeholder="who took it" @update:model-value="( v ) => patch( { author: v } )"></cdx-text-input>
				</div>
				<div v-if="fields.url" class="iw-source__field">
					<label class="iw-source__flabel">Link to the original</label>
					<cdx-text-input :model-value="sel.url || ''" placeholder="https://…" @update:model-value="( v ) => patch( { url: v } )"></cdx-text-input>
					<template v-if="lookupNote">
						<cdx-message v-if="lookupNote.type === 'error'" type="error" inline>{{ lookupNote.text }}</cdx-message>
						<p v-else class="iw-source__hint">{{ lookupNote.text }}</p>
					</template>
				</div>
			</template>
		</template>

		<!-- logo: the licence is fixed, so the only thing to ask is where it came
		     from, and that is optional. In batch mode the link sits in the stage's
		     own list, one per logo, as it does for found photos. -->
		<template v-else-if="sel.branch === 'logo'">
			<cdx-message type="notice" inline>
				We mark logos as copyright and use them only to show what they belong to. You don't need to choose a licence.
			</cdx-message>
			<div v-if="perItemFields" class="iw-source__field">
				<label class="iw-source__flabel">Where you got it (optional)</label>
				<cdx-text-input :model-value="sel.url || ''" placeholder="https://…" @update:model-value="( v ) => patch( { url: v } )"></cdx-text-input>
				<p class="iw-source__hint">The page you copied it from, such as the park's own website.</p>
			</div>
		</template>

		<!-- unsure -->
		<cdx-message v-else-if="sel.branch === 'unsure'" type="notice" inline>
			We'll record these as unknown origin and a patroller will check. They stay live in the meantime.
		</cdx-message>
	</div>
</template>

<script>
// One item's source, fully controlled: the four branches (mine / found /
// unsure / logo) and their fields. Emits `update` patches merged by the parent into the
// item's selection; never holds selection state itself, so the same widget
// drives the batch choice and each per-photo row. `perItemFields=false` hides
// the found credit/link/licence inputs — in batch mode those stay per-photo and
// are shown in the stage's own list, since a link differs for every photo.
//
// The two open/closed refs are view state, not selection state: an answered
// question collapses to one line so the follow-up sits directly beneath the
// answer it depends on (DR-002 §2.1). The parent still owns every value.
const { defineComponent, computed, ref, watch } = require( 'vue' );
const { CdxTextInput, CdxMessage } = require( '@wikimedia/codex' );
const Option = require( './image-wizard-option.vue' );
const LicencePicker = require( './image-wizard-licence-picker.vue' );
const LicencePreview = require( './image-wizard-licence-preview.vue' );
const { SOURCE_GROUPS, foundModeOf, sourceCfg, fieldsFor } = require( './image-wizard-source.js' );
const { EG_TEMPLATE } = require( './image-wizard-licences.js' );

// Declared once so the option list and the collapsed summary line cannot drift.
const BRANCHES = [
	{ value: 'mine', label: 'I took this myself', description: 'This starts as CC BY-SA. You can change it.' },
	{ value: 'found', label: 'I found this elsewhere', description: 'Someone else took it.' },
	{ value: 'unsure', label: 'I\'m not sure where it\'s from', description: 'That\'s fine. We\'ll check.' },
	{ value: 'logo', label: 'It\'s a logo', description: 'The logo of a park, ride or company.' }
];

const FOUND_MODES = [
	{ value: 'known', label: 'I know where it\'s from', description: '' },
	{ value: 'unsure-lic', label: 'I\'m not sure how it\'s licensed', description: 'Give a link and we\'ll check.' }
];

function labelOf( list, value ) {
	const hit = list.filter( function ( o ) { return o.value === value; } )[ 0 ];
	return hit ? hit.label : '';
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardSourcePicker',
	components: { ImageWizardOption: Option, LicencePicker, LicencePreview, CdxTextInput, CdxMessage },

	props: {
		selection:     { type: Object, default: function () { return {}; } },
		perItemFields: { type: Boolean, default: true },
		// The uploader's account, for the own-work credit. Passed in rather than
		// read from mw.config here so the widget stays testable and controlled.
		currentUser:   { type: String, default: '' },
		// The line under the link for a source whose licence is read from it
		// ({ type: 'pending'|'ok'|'error', text }). The stage owns the lookup.
		lookupNote:    { type: Object, default: null }
	},
	emits: [ 'update' ],

	setup( props, { emit } ) {
		const sel       = computed( () => props.selection || {} );
		const foundMode = computed( () => foundModeOf( sel.value ) );
		const cfg       = computed( () => sourceCfg( sel.value ) );
		const fields    = computed( () => fieldsFor( sel.value ) );

		// Open while unanswered. Re-open if the parent clears the answer, which
		// is how the stage resets a row; picking is handled by the choosers so
		// that re-picking the same value still closes the list.
		const branchOpen = ref( !sel.value.branch );
		const modeOpen   = ref( !sel.value.foundMode );
		watch( () => sel.value.branch, ( b ) => { if ( !b ) { branchOpen.value = true; } } );
		watch( () => sel.value.foundMode, ( m ) => { if ( !m ) { modeOpen.value = true; } } );

		const branchLabel = computed( () => labelOf( BRANCHES, sel.value.branch ) );
		const modeLabel   = computed( () => labelOf( FOUND_MODES, foundMode.value ) );

		function patch( p ) { emit( 'update', p ); }
		function onLicence( p ) { emit( 'update', { licenceId: p.licenceId, customLicence: p.customLicence } ); }
		// Choosing "I took this myself" seeds the credit with the account name.
		// Only when there isn't one already: switching away and back must not
		// overwrite a name the user typed.
		function chooseBranch( branch ) {
			branchOpen.value = false;
			const p = { branch };
			if ( branch === 'mine' && props.currentUser && !( sel.value.credit || '' ).trim() ) {
				p.credit = props.currentUser;
			}
			patch( p );
		}
		function chooseMode( foundMode ) { modeOpen.value = false; patch( { foundMode } ); }

		return {
			sel, foundMode, cfg, fields, SOURCE_GROUPS, BRANCHES, FOUND_MODES,
			branchOpen, modeOpen, branchLabel, modeLabel,
			patch, onLicence, chooseBranch, chooseMode, egTemplate: EG_TEMPLATE
		};
	}
} );
</script>
