<template>
	<div class="iw-licpicker">
		<p v-if="!expanded" class="iw-licsummary">
			Licence: <strong class="iw-licsummary__name">{{ licenceLabel }}</strong>
			<button type="button" class="iw-linkbtn" @click="expanded = true">change licence</button>
		</p>

		<template v-else>
			<div class="iw-optionlist">
				<image-wizard-option
					v-for="lid in MINE_LICENCES"
					:key="lid"
					:label="LICENCE_MAP[ lid ].label"
					:selected="licenceId === lid"
					@select="pick( lid )"
				></image-wizard-option>
				<image-wizard-option
					label="Custom licence…"
					description="Paste a licence template"
					:selected="licenceId === 'custom'"
					@select="pick( 'custom' )"
				></image-wizard-option>
			</div>

			<div v-if="licenceId === 'custom'" class="iw-source__field iw-source__field--custom">
				<label class="iw-source__flabel">Licence template</label>
				<div class="iw-source__inputrow">
					<cdx-text-input :model-value="customLicence" :placeholder="egTemplate" @update:model-value="onCustom"></cdx-text-input>
					<licence-preview :wikitext="customLicence"></licence-preview>
				</div>
				<p class="iw-source__hint">We add this to the file page exactly as you type it, for example {{ egPdSelf }}.</p>
			</div>
			<div v-else class="iw-source__previewrow">
				<licence-preview :wikitext="card" label="Preview selected licence"></licence-preview>
			</div>
		</template>
	</div>
</template>

<script>
// Controlled licence picker — the "own work" CC presets + a custom-template
// option with an on-demand Preview. Emits a single `change` { licenceId,
// customLicence } so the parent owns the value; used both for the batch licence
// and for each per-photo row (the same widget, different binding).
//
// Collapsed by default: almost nobody changes CC BY-SA, so the options start
// folded behind a one-line "Licence: … change licence" summary and only unfold
// on request. A custom template forces it open (the input has to be reachable),
// including when the value is set from outside — hence the watcher.
const { defineComponent, computed, ref, watch } = require( 'vue' );
const { CdxTextInput } = require( '@wikimedia/codex' );
const Option = require( './image-wizard-option.vue' );
const LicencePreview = require( './image-wizard-licence-preview.vue' );
const { LICENCE_MAP, MINE_LICENCES, cardFor, labelFor, EG_TEMPLATE, EG_PDSELF } = require( './image-wizard-licences.js' );

module.exports = exports = defineComponent( {
	name: 'ImageWizardLicencePicker',
	components: { ImageWizardOption: Option, LicencePreview, CdxTextInput },

	props: {
		licenceId:     { type: String, default: 'cc-by-sa-4.0' },
		customLicence: { type: String, default: '' }
	},
	emits: [ 'change' ],

	setup( props, { emit } ) {
		const expanded = ref( props.licenceId === 'custom' );
		const card = computed( () => cardFor( props.licenceId, props.customLicence ) );
		const licenceLabel = computed( () => labelFor( props.licenceId, props.customLicence ) );

		watch( () => props.licenceId, function ( lid ) {
			if ( lid === 'custom' ) { expanded.value = true; }
		} );

		function pick( lid ) { emit( 'change', { licenceId: lid, customLicence: props.customLicence } ); }
		function onCustom( v ) { emit( 'change', { licenceId: 'custom', customLicence: v } ); }
		return { LICENCE_MAP, MINE_LICENCES, card, licenceLabel, expanded, pick, onCustom, egTemplate: EG_TEMPLATE, egPdSelf: EG_PDSELF };
	}
} );
</script>
