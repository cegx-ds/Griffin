#!/bin/bash

METADATA_FILE="${1:?Error: metadata.txt file path required as argument}"
echo "Using metadata file: $METADATA_FILE"

mkdir -p data
echo "Created data directory."

duet_samples=($(awk -F',' '$15=="PASS" && ($9=="CONTROL" || $9=="IV") && $14=="False" {print $2}' "$METADATA_FILE" | tail -n +1))
echo "Number of duet samples: ${#duet_samples[@]}"
# duet_samples="CEG1407-SY01-D894-006 CEG1407-SY01-D894-007" #Limiting to these two samples for testing
echo "Found duet samples: ${duet_samples[*]}"


MANIFEST_FILE="${2:?Error: manifest file path required as argument}"
echo "Using manifest file: $MANIFEST_FILE"

declare -A run_paths
while IFS=',' read -r run_id zarr_path nf_path || [[ -n "$run_id$zarr_path$nf_path" ]]; do
    run_paths["$run_id"]="$nf_path"
done < "$MANIFEST_FILE"
echo "Loaded run paths from manifest."
echo "Run IDs: ${!run_paths[@]}"

for sample in "${duet_samples[@]}"; do
    # Skip if subsampled BAM already exists
    if [[ -f "data/${sample}_sub.bam" ]]; then
        echo "Skipping sample: $sample — data/${sample}_sub.bam already exists."
        continue
    fi

    run_id=$(echo "$sample" | tr -d 'CEG' | cut -d'-' -f1)
    if [[ -n "${run_paths[$run_id]}" ]]; then
        nf_path="${run_paths[$run_id]}"
        echo "Copying files for sample: $sample from run_id: $run_id"
        nf_path="${nf_path%/diagnostics/*}"
        echo "Found Nextflow path: $nf_path"

        if [[ "$nf_path" == *"nf-reports"* ]]; then
            nf_path="${nf_path//nf-reports/nf-results}"
        fi

        bam_path="${nf_path}/sample_outputs/bams/${sample}.genome.GRCh38Decoy_primary_assembly.dedup.bam"
        
        cram_path="${nf_path}/sample_outputs/crams/${sample}.genome.GRCh38Decoy_primary_assembly.dedup.cram"

        if gsutil -q stat "$bam_path" 2>/dev/null; then
            command="samtools view -@12 -s 0.10 ${bam_path} -b -o data/${sample}_sub.bam"
            echo "Running command: $command"
            eval "$command"
        elif gsutil -q stat "$cram_path" 2>/dev/null; then
            echo "BAM not found, using CRAM: $cram_path"
            local_cram="data/${sample}.cram"
            gsutil -m cp "$cram_path" "$local_cram"
            gsutil -m cp "${cram_path}.crai" "${local_cram}.crai"
            command="samtools view -@12 -s 0.10 ${local_cram} -T /scratch/reference/GRCh38Decoy.fa -b -o data/${sample}_sub.bam"
            echo "Running command: $command"
            eval "$command"
            rm "$local_cram" "${local_cram}.crai"
        else
            echo "Neither BAM nor CRAM found for sample: $sample"
            echo "  Checked BAM:  $bam_path"
            echo "  Checked CRAM: $cram_path"
            continue
        fi

        samtools index "data/${sample}_sub.bam"
        echo "Copied and subsampled BAM for sample: $sample"
    else
        echo "No run path found for sample: $sample with run_id: $run_id"
    fi
done
####RUN WITH 
#bin/get_CRC_data.sh ~/cc-analysis/projects/demonstrations/liquidbx_crc_24H1/metadata/metadata.csv  ~/cc-analysis/projects/demonstrations/liquidbx_crc_24H1/metadata/manifest.csv
